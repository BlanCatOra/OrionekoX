// 真实桥接连调脚本：用产品代码连接本地运行的 ox-harness-bridge.py。
//
// 用法（在 flutter 目录下，桥接需先启动并带 --enable-fake）：
//   dart run test/harness/support/harness_bridge_smoke.dart \
//       http://127.0.0.1:18787 harness-test-token
//
// 脚本只做本地联调，不进入产品运行路径，也不被 flutter test 收集。
import 'dart:async';
import 'dart:io';

import 'package:orionekox/core/services/harness/harness.dart';

Future<void> main(List<String> args) async {
  final endpoint = args.isNotEmpty ? args[0] : 'http://127.0.0.1:18787';
  final token = args.length > 1 ? args[1] : 'harness-test-token';
  final config = OxHarnessConnectionConfig(
    harness: 'fake',
    endpoint: endpoint,
    token: token,
    cwd: Directory.systemTemp.path,
  );

  final root = await Directory.systemTemp.createTemp('ox_harness_smoke_');
  final service = OxHarnessService.withRoot(root);
  var failures = 0;

  void check(String label, bool ok, [String detail = '']) {
    stdout.writeln(
      '${ok ? 'PASS' : 'FAIL'} $label${detail.isEmpty ? '' : ' · $detail'}',
    );
    if (!ok) failures += 1;
  }

  try {
    // 1. 健康探测：真实握手能力
    final health = await service.health(config);
    check('health ok', health.ok, health.message);
    check(
      'health capability ready',
      health.capability.state == OxHarnessCapabilityState.ready,
    );
    check('health compact channel', health.capability.compact.isNotEmpty,
        health.capability.compact);

    // 2. 首轮：创建会话并收到 done
    final first = _Recorder();
    await service
        .turn(
          config: config,
          owner: 'smoke-chat-1',
          userId: 'm1',
          rows: <OxHarnessHistoryRow>[
            const OxHarnessHistoryRow(id: 'm1', role: 'user', content: '联调第一问'),
          ],
          callbacks: first.callbacks,
        )
        .done
        .timeout(const Duration(seconds: 30));
    check('turn1 done', first.dones.length == 1, first.dones.join('|'));
    check('turn1 no error', first.errors.isEmpty, first.errors.join('|'));
    check('turn1 text', first.texts.join().contains('联调第一问'));
    check('turn1 tool_call projected', first.toolCalls.isNotEmpty);
    check('turn1 tool_result projected', first.toolResults.isNotEmpty);
    check('turn1 context received', first.contexts.isNotEmpty);

    final bridge1 = await service.bridgeOf('smoke-chat-1', config);
    final native1 = await service.nativeSessionOf('smoke-chat-1', config);
    check('bridge session bound', bridge1.isNotEmpty, bridge1);
    check('native session bound', native1.isNotEmpty, native1);

    // 3. 第二轮复用同一桥接会话
    final second = _Recorder();
    await service
        .turn(
          config: config,
          owner: 'smoke-chat-1',
          userId: 'm2',
          rows: <OxHarnessHistoryRow>[
            const OxHarnessHistoryRow(id: 'm1', role: 'user', content: '联调第一问'),
            OxHarnessHistoryRow(
              id: 'a1',
              role: 'assistant',
              content: first.dones.first.split('|').first,
              turn: 'm1',
              finalRow: true,
            ),
            const OxHarnessHistoryRow(id: 'm2', role: 'user', content: '联调第二问'),
          ],
          callbacks: second.callbacks,
        )
        .done
        .timeout(const Duration(seconds: 30));
    check('turn2 done', second.dones.length == 1);
    check('turn2 no error', second.errors.isEmpty, second.errors.join('|'));
    final bridge2 = await service.bridgeOf('smoke-chat-1', config);
    check('turn2 reuses bridge session', bridge2 == bridge1,
        '$bridge1 -> $bridge2');

    // 4. 第二个对话持有独立会话
    final other = _Recorder();
    await service
        .turn(
          config: config,
          owner: 'smoke-chat-2',
          userId: 'n1',
          rows: <OxHarnessHistoryRow>[
            const OxHarnessHistoryRow(id: 'n1', role: 'user', content: '另一个对话'),
          ],
          callbacks: other.callbacks,
        )
        .done
        .timeout(const Duration(seconds: 30));
    check('other chat done', other.dones.length == 1);
    check('other chat no error', other.errors.isEmpty, other.errors.join('|'));
    final otherBridge = await service.bridgeOf('smoke-chat-2', config);
    check('two chats isolated', otherBridge.isNotEmpty && otherBridge != bridge1,
        '$bridge1 vs $otherBridge');
    check(
      'other chat content isolated',
      !other.dones.first.contains('联调第一问'),
    );

    // 5. 上下文查询
    final context = await service.context(config, 'smoke-chat-1');
    check('context ok', context.ok, context.message);

    // 6. compact
    final compact = await service.compact(config, 'smoke-chat-1');
    check('compact ok', compact.contains('原生压缩完成'), compact);

    // 7. 取消：真实连接上取消后不产生 done
    final cancelled = _Recorder();
    final handle = service.turn(
      config: config,
      owner: 'smoke-chat-3',
      userId: 'c1',
      rows: <OxHarnessHistoryRow>[
        const OxHarnessHistoryRow(id: 'c1', role: 'user', content: 'slow 取消测试'),
      ],
      callbacks: cancelled.callbacks,
    );
    await Future<void>.delayed(const Duration(milliseconds: 120));
    handle.cancel();
    await handle.done.timeout(const Duration(seconds: 20));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    check('cancel stops done', cancelled.dones.isEmpty);
    check('cancel reports no error', cancelled.errors.isEmpty,
        cancelled.errors.join('|'));

    // 8. 取消后重发同一轮
    final retried = _Recorder();
    await service
        .turn(
          config: config,
          owner: 'smoke-chat-3',
          userId: 'c1',
          rows: <OxHarnessHistoryRow>[
            const OxHarnessHistoryRow(id: 'c1', role: 'user', content: 'slow 取消测试'),
          ],
          callbacks: retried.callbacks,
        )
        .done
        .timeout(const Duration(seconds: 30));
    check('resend after cancel done', retried.dones.length == 1);
    check('resend after cancel no error', retried.errors.isEmpty,
        retried.errors.join('|'));

    // 9. 失败路径：prompt 含 fail 时桥接返回 error 事件
    final failing = _Recorder();
    await service
        .turn(
          config: config,
          owner: 'smoke-chat-4',
          userId: 'f1',
          rows: <OxHarnessHistoryRow>[
            const OxHarnessHistoryRow(
              id: 'f1',
              role: 'user',
              content: 'fail 触发后端错误',
            ),
          ],
          callbacks: failing.callbacks,
        )
        .done
        .timeout(const Duration(seconds: 30));
    check('error event reported', failing.errors.isNotEmpty,
        failing.errors.join('|'));
    check('error event no done', failing.dones.isEmpty);

    // 10. 附件上传：真实桥接的流式上传与回执核对
    final file = File('${root.path}${Platform.pathSeparator}note.txt');
    await file.writeAsString('联调附件内容');
    final attachment = await service.describeAttachment(
      owner: 'smoke-chat-1',
      messageId: 'm3',
      filePath: file.path,
      displayName: 'note.txt',
      kind: 'file',
    );
    final withFile = _Recorder();
    await service
        .turn(
          config: config,
          owner: 'smoke-chat-1',
          userId: 'm3',
          rows: <OxHarnessHistoryRow>[
            const OxHarnessHistoryRow(id: 'm1', role: 'user', content: '联调第一问'),
            const OxHarnessHistoryRow(id: 'm2', role: 'user', content: '联调第二问'),
            const OxHarnessHistoryRow(id: 'm3', role: 'user', content: '带附件'),
          ],
          callbacks: withFile.callbacks,
          attachments: <String, OxHarnessAttachmentsForRow>{'m3': () => [attachment]},
        )
        .done
        .timeout(const Duration(seconds: 30));
    check('attachment turn done', withFile.dones.length == 1);
    check('attachment turn no error', withFile.errors.isEmpty,
        withFile.errors.join('|'));
    check(
      'attachment described in reply',
      withFile.texts.join().contains('attachments='),
      withFile.texts.join(),
    );
    check('attachment upload status', withFile.statuses.isNotEmpty,
        withFile.statuses.join('|'));

    // 11. 错误令牌：真实 401
    final badAuth = await service.health(
      OxHarnessConnectionConfig(
        harness: 'fake',
        endpoint: endpoint,
        token: 'wrong-token',
        cwd: Directory.systemTemp.path,
      ),
    );
    check('bad token rejected', !badAuth.ok, badAuth.message);
    check(
      'bad token capability failed',
      badAuth.capability.state == OxHarnessCapabilityState.failed,
    );

    // 12. 不存在的后端
    final unknown = await service.health(
      OxHarnessConnectionConfig(
        harness: 'hermes',
        endpoint: endpoint,
        token: token,
        cwd: Directory.systemTemp.path,
      ),
    );
    check('unknown backend reported', !unknown.ok, unknown.message);
  } finally {
    if (await root.exists()) await root.delete(recursive: true);
  }

  stdout.writeln(
    failures == 0 ? 'SMOKE_RESULT: ALL PASSED' : 'SMOKE_RESULT: $failures FAILED',
  );
  exit(failures == 0 ? 0 : 1);
}

class _Recorder {
  final List<String> texts = <String>[];
  final List<String> toolCalls = <String>[];
  final List<String> toolResults = <String>[];
  final List<String> statuses = <String>[];
  final List<Map<String, dynamic>> contexts = <Map<String, dynamic>>[];
  final List<String> errors = <String>[];
  final List<String> dones = <String>[];

  OxHarnessTurnCallbacks get callbacks => OxHarnessTurnCallbacks(
        onText: texts.add,
        onToolCall: (name, args) => toolCalls.add('$name|$args'),
        onToolResult: (name, content, isError, {String? outcome}) =>
            toolResults.add('$name|$content|$isError'),
        onStatus: (state, message) => statuses.add('$state|$message'),
        onContext: contexts.add,
        onError: errors.add,
        onDone: (text, native) => dones.add('$text|$native'),
      );
}
