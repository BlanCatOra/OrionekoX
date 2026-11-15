import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/harness/harness_attachment.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/harness/harness_sessions.dart';
import 'package:orionekox/core/services/harness/harness_transport.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';

class RejectGeneratedStore extends OxHarnessMemoryConversationStore {
  @override
  Future<void> write(OxHarnessConversation conversation) {
    if (conversation.pending?['generated'] != null) {
      throw FileSystemException('test receipt write failed');
    }
    return super.write(conversation);
  }
}

class BridgeFixture {
  BridgeFixture(this.server) {
    server.listen((request) async {
      await request.drain<void>();
      if (request.uri.path == '/v1/sessions') {
        if (!created.isCompleted) created.complete();
        if (holdCreation) await release.future;
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'session': {'session_id': 's1', 'native_session': ''},
          }),
        );
        await request.response.close();
      } else if (request.uri.path.endsWith('/turns')) {
        request.response.bufferOutput = false;
        request.response.headers.contentType = ContentType(
          'application',
          'x-ndjson',
        );
        request.response.write(
          '{"type":"text","session_id":"s1","text":"hello"}\n',
        );
        await request.response.flush();
        if (!streaming.isCompleted) streaming.complete();
        if (holdStream) await release.future;
        request.response.write(
          '{"type":"done","session_id":"s1","text":"hello"}\n',
        );
        await request.response.close();
      } else if (request.uri.path.endsWith('/context')) {
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'context': {
              'should_compact': request.uri.path.contains('/a/'),
              'prompt_tokens': request.uri.path.contains('/a/') ? 90 : 1,
              'context_budget': 100,
            },
          }),
        );
        await request.response.close();
      } else {
        request.response.statusCode = 404;
        await request.response.close();
      }
    });
  }
  final HttpServer server;
  bool holdCreation = false;
  bool holdStream = false;
  final created = Completer<void>();
  final streaming = Completer<void>();
  final release = Completer<void>();
  OxHarnessConnectionConfig get config => OxHarnessConnectionConfig(
    harness: 'claude',
    endpoint: 'http://127.0.0.1:${server.port}',
    authType: 'none',
  );
  Future<void> close() async {
    if (!release.isCompleted) release.complete();
    await server.close(force: true);
  }
}

List<OxHarnessHistoryRow> rows(String id) => [
  OxHarnessHistoryRow(id: id, role: 'user', content: 'hello'),
];

void main() {
  late BridgeFixture bridge;
  setUp(
    () async => bridge = BridgeFixture(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    ),
  );
  tearDown(() async => bridge.close());

  test('cancel completes while session-create response is withheld', () async {
    bridge.holdCreation = true;
    final outcomes = <String>[];
    final handle = OxHarnessTransport().turn(
      config: bridge.config,
      sessions: OxHarnessSessions(OxHarnessMemoryConversationStore()),
      owner: 'owner',
      userId: 'u',
      rows: rows('u'),
      callbacks: OxHarnessTurnCallbacks(
        onDone: (_, _) => outcomes.add('done'),
        onError: (_) => outcomes.add('error'),
      ),
    );
    await bridge.created.future;
    handle.cancel();
    var settledBeforeRelease = false;
    await handle.done
        .then<void>((_) {
          settledBeforeRelease = true;
        })
        .timeout(const Duration(milliseconds: 300), onTimeout: () {});
    final completedAtCancellationDeadline = settledBeforeRelease;
    bridge.release.complete();
    await handle.done;
    expect(outcomes, isEmpty);
    expect(
      completedAtCancellationDeadline,
      isTrue,
      reason: 'cancellation must settle without a server response',
    );
  });

  test('turn read timeout also covers idle response body', () async {
    bridge.holdStream = true;
    final outcomes = <String>[];
    final handle =
        OxHarnessTransport(turnReadTimeout: const Duration(milliseconds: 80))
            .turn(
              config: bridge.config,
              sessions: OxHarnessSessions(OxHarnessMemoryConversationStore()),
              owner: 'owner',
              userId: 'u',
              rows: rows('u'),
              callbacks: OxHarnessTurnCallbacks(
                onDone: (_, _) => outcomes.add('done'),
                onError: (_) => outcomes.add('error'),
              ),
            );
    await bridge.streaming.future;
    var settledDuringIdle = false;
    await handle.done
        .then<void>((_) {
          settledDuringIdle = true;
        })
        .timeout(const Duration(milliseconds: 350), onTimeout: () {});
    final completedAtReadDeadline = settledDuringIdle;
    bridge.release.complete();
    await handle.done;
    expect(
      completedAtReadDeadline,
      isTrue,
      reason: 'idle stream exceeded its configured read timeout',
    );
    expect(outcomes, ['error']);
  });

  test('receipt persistence failure emits one terminal callback', () async {
    final outcomes = <String>[];
    final handle = OxHarnessTransport().turn(
      config: bridge.config,
      sessions: OxHarnessSessions(RejectGeneratedStore()),
      owner: 'owner',
      userId: 'u',
      rows: rows('u'),
      callbacks: OxHarnessTurnCallbacks(
        onDone: (_, _) => outcomes.add('done'),
        onError: (_) => outcomes.add('error'),
      ),
    );
    await handle.done;
    expect(outcomes, [
      'error',
    ], reason: 'do not deliver done before durable receipt succeeds');
  });

  test('context and compact hint are isolated by conversation owner', () async {
    final transport = OxHarnessTransport();
    final first = OxHarnessService(transport: transport);
    final second = OxHarnessService(transport: transport);
    for (final entry in [MapEntry(first, 'a'), MapEntry(second, 'b')]) {
      final prepared = await entry.key.sessions.prepare(
        owner: entry.value,
        config: bridge.config,
        rows: rows('u'),
        userId: 'u',
        system: '',
      );
      await entry.key.sessions.bind(
        owner: entry.value,
        config: bridge.config,
        userId: 'u',
        attempt: prepared.attempt,
        bridge: entry.value,
        nativeSession: '',
      );
      final result = await entry.key.context(bridge.config, entry.value);
      expect(result.ok, isTrue);
    }
    // 接口适配：shouldCompact 现在按对话归属取键，需显式传 owner。
    expect(
      first.shouldCompact(bridge.config, 'a'),
      isTrue,
      reason: 'owner b must not overwrite owner a context',
    );
    expect(second.shouldCompact(bridge.config, 'b'), isFalse);
  });

  for (final invalidBytes in [null, '999']) {
    test('attachment receipt rejects invalid bytes $invalidBytes', () async {
      final dir = await Directory.systemTemp.createTemp(
        'harness-receipt-review-',
      );
      addTearDown(() => dir.delete(recursive: true));
      final file = await File('${dir.path}/sample.txt').writeAsString('abc');
      final attachment = await OxHarnessAttachment.describe(
        owner: 'o',
        messageId: 'm',
        filePath: file.path,
        displayName: 'sample.txt',
        kind: 'file',
      );
      final receipt = attachment.toManifest();
      if (invalidBytes == null) {
        receipt.remove('bytes');
      } else {
        receipt['bytes'] = invalidBytes;
      }
      expect(
        () => OxHarnessAttachment.verifyReceipt(receipt, attachment),
        throwsA(isA<OxHarnessException>()),
      );
    });
  }
}
