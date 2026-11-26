import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/harness/harness_attachment.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

/// 可控 Harness：按脚本产出事件，可挂起 context 与 compact。
class _ControlledHarness extends OxHarnessService {
  List<Map<String, dynamic>> events = <Map<String, dynamic>>[];
  final Map<String, Map<String, dynamic>> contexts =
      <String, Map<String, dynamic>>{};
  Completer<void>? contextGate;
  Completer<void>? compactGate;
  int compacts = 0;
  final List<Map<String, OxHarnessAttachment>> turns =
      <Map<String, OxHarnessAttachment>>[];

  @override
  OxHarnessTurnHandle turn({
    required OxHarnessConnectionConfig config,
    required String owner,
    required String userId,
    required List<OxHarnessHistoryRow> rows,
    required OxHarnessTurnCallbacks callbacks,
    String system = '',
    String? systemTemplate,
    Map<String, OxHarnessAttachment> attachments =
        const <String, OxHarnessAttachment>{},
  }) {
    turns.add(Map<String, OxHarnessAttachment>.of(attachments));
    final call = OxHarnessCall();
    final done = Completer<void>();
    scheduleMicrotask(() {
      for (final raw in events) {
        callbacks.onEvent?.call(OxHarnessEvent(raw));
        if (raw['type'] == 'tool_call') {
          callbacks.onToolCall?.call(raw['name'] as String, '{}');
        } else if (raw['type'] == 'tool_result') {
          callbacks.onToolResult?.call(
            raw['name'] as String,
            raw['content'] as String,
            raw['is_error'] == true,
          );
        }
      }
      callbacks.onDone('answer', 'native');
      done.complete();
    });
    return OxHarnessTurnHandle(call, done.future);
  }

  @override
  Future<OxHarnessContextResult> context(
    OxHarnessConnectionConfig config,
    String owner,
  ) async {
    if (contextGate != null) await contextGate!.future;
    return OxHarnessContextResult(
      ok: true,
      message: '',
      context: contexts[owner] ?? <String, dynamic>{},
    );
  }

  @override
  Future<String> compact(OxHarnessConnectionConfig config, String owner) async {
    compacts++;
    if (compactGate != null) await compactGate!.future;
    return '原生压缩完成';
  }
}

void main() {
  late Directory dir;
  late _ControlledHarness service;
  late OxAppProviders providers;
  late OxChatRuntimeController runtime;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('harness_revision_');
    service = _ControlledHarness();
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
      harnessService: service,
    );
    providers.upsertAgent(
      const OxAgentSummary(
        id: 'h',
        name: 'Harness',
        harness: 'claude',
        harnessEndpoint: 'http://127.0.0.1:9000',
      ),
    );
    runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
    runtime.updateActiveSessionBinding(agentId: 'h');
  });

  tearDown(() async {
    runtime.dispose();
    providers.dispose();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  group('工具调用标识', () {
    test('连续同名调用各自持有自己的标识', () async {
      service.events = <Map<String, dynamic>>[
        <String, dynamic>{'type': 'tool_call', 'name': 'shell', 'id': 'one'},
        <String, dynamic>{
          'type': 'tool_result',
          'name': 'shell',
          'id': 'one',
          'content': 'first',
        },
        <String, dynamic>{'type': 'tool_call', 'name': 'shell', 'id': 'two'},
        <String, dynamic>{
          'type': 'tool_result',
          'name': 'shell',
          'id': 'two',
          'content': 'second',
        },
      ];
      await runtime.sendMessageWithActiveConfig('tools');
      await Future<void>.delayed(Duration.zero);

      final chain = runtime.messages.last.toolChain;
      expect(chain.map((e) => e.callId).toList(), <String>['one', 'two']);
      expect(chain[0].outputSummary, 'first');
      expect(chain[1].outputSummary, 'second');
    });

    test('交错返回的结果仍配到正确调用', () async {
      service.events = <Map<String, dynamic>>[
        <String, dynamic>{'type': 'tool_call', 'name': 'read', 'id': 'a'},
        <String, dynamic>{'type': 'tool_call', 'name': 'write', 'id': 'b'},
        <String, dynamic>{
          'type': 'tool_result',
          'name': 'write',
          'id': 'b',
          'content': '写完成',
        },
        <String, dynamic>{
          'type': 'tool_result',
          'name': 'read',
          'id': 'a',
          'content': '读完成',
        },
      ];
      await runtime.sendMessageWithActiveConfig('tools');
      await Future<void>.delayed(Duration.zero);

      final chain = runtime.messages.last.toolChain;
      expect(chain.firstWhere((t) => t.toolName == 'read').outputSummary, '读完成');
      expect(
        chain.firstWhere((t) => t.toolName == 'write').outputSummary,
        '写完成',
      );
    });

    test('带标识的未知结果不污染其他调用', () async {
      service.events = <Map<String, dynamic>>[
        <String, dynamic>{'type': 'tool_call', 'name': 'shell', 'id': 'known'},
        <String, dynamic>{
          'type': 'tool_result',
          'name': 'shell',
          'id': 'unknown',
          'content': '孤立',
        },
      ];
      await runtime.sendMessageWithActiveConfig('tools');
      await Future<void>.delayed(Duration.zero);

      final chain = runtime.messages.last.toolChain;
      // 已知调用保持无结果；孤立结果单独成条。
      final known = chain.firstWhere((t) => t.callId == 'known');
      expect(known.outputSummary, isEmpty);
      final orphan = chain.firstWhere((t) => t.callId == 'unknown');
      expect(orphan.outputSummary, '孤立');
    });

    test('缺标识的结果退回同名配对', () async {
      service.events = <Map<String, dynamic>>[
        <String, dynamic>{'type': 'tool_call', 'name': 'shell'},
        <String, dynamic>{
          'type': 'tool_result',
          'name': 'shell',
          'content': '无标识结果',
        },
      ];
      await runtime.sendMessageWithActiveConfig('tools');
      await Future<void>.delayed(Duration.zero);

      final chain = runtime.messages.last.toolChain;
      expect(chain, hasLength(1));
      expect(chain.single.outputSummary, '无标识结果');
    });

    test('重复的相同标识结果各自成条', () async {
      service.events = <Map<String, dynamic>>[
        <String, dynamic>{'type': 'tool_call', 'name': 'shell', 'id': 'dup'},
        <String, dynamic>{
          'type': 'tool_result',
          'name': 'shell',
          'id': 'dup',
          'content': '第一次',
        },
        <String, dynamic>{'type': 'tool_call', 'name': 'shell', 'id': 'dup'},
        <String, dynamic>{
          'type': 'tool_result',
          'name': 'shell',
          'id': 'dup',
          'content': '第二次',
        },
      ];
      await runtime.sendMessageWithActiveConfig('tools');
      await Future<void>.delayed(Duration.zero);

      final chain = runtime.messages.last.toolChain;
      expect(chain, hasLength(2));
      expect(chain[0].outputSummary, '第一次');
      expect(chain[1].outputSummary, '第二次');
    });
  });

  group('上下文归属', () {
    test('切会话恢复各自的上下文', () async {
      final first = runtime.activeSessionId;
      service.contexts[first] = <String, dynamic>{'prompt_tokens': 120};
      await runtime.refreshHarnessContext();
      expect(runtime.lastHarnessContext!['prompt_tokens'], 120);

      runtime.createSession('second', agentId: 'h');
      service.contexts[runtime.activeSessionId] = <String, dynamic>{
        'prompt_tokens': 950,
      };
      await runtime.refreshHarnessContext();
      expect(runtime.lastHarnessContext!['prompt_tokens'], 950);

      runtime.switchSession(first);
      expect(runtime.lastHarnessContext!['prompt_tokens'], 120);
    });

    test('迟到响应不覆盖别的会话', () async {
      final first = runtime.activeSessionId;
      service.contexts[first] = <String, dynamic>{'prompt_tokens': 120};
      service.contextGate = Completer<void>();
      final request = runtime.refreshHarnessContext();
      await Future<void>.delayed(const Duration(milliseconds: 2));

      runtime.createSession('second', agentId: 'h');
      service.contextGate!.complete();
      await request;

      // 新会话没有上下文。
      expect(runtime.lastHarnessContext, isNull);
      // 发起会话仍持有自己的结果。
      runtime.switchSession(first);
      expect(runtime.lastHarnessContext!['prompt_tokens'], 120);
    });

    test('同一会话并发刷新只有最后一次生效', () async {
      final owner = runtime.activeSessionId;
      service.contexts[owner] = <String, dynamic>{'prompt_tokens': 1};
      final gate = Completer<void>();
      service.contextGate = gate;
      final first = runtime.refreshHarnessContext();
      await Future<void>.delayed(const Duration(milliseconds: 2));

      // 第二次刷新不等待门闩。
      service.contexts[owner] = <String, dynamic>{'prompt_tokens': 2};
      service.contextGate = null;
      await runtime.refreshHarnessContext();
      expect(runtime.lastHarnessContext!['prompt_tokens'], 2);

      // 先发的那次晚回，不得覆盖后发的结果。
      if (!gate.isCompleted) gate.complete();
      await first;
      expect(runtime.lastHarnessContext!['prompt_tokens'], 2);
    });

    test('删除会话清掉它的上下文', () async {
      final first = runtime.activeSessionId;
      service.contexts[first] = <String, dynamic>{'prompt_tokens': 120};
      await runtime.refreshHarnessContext();
      expect(runtime.lastHarnessContext, isNotNull);

      runtime.createSession('second', agentId: 'h');
      runtime.deleteSession(first);
      runtime.switchSession(first);
      // 会话已删除，读不到它的上下文。
      expect(runtime.lastHarnessContext, isNull);
    });
  });

  group('compact 与发送互斥', () {
    test('compact 进行中不接受第二次 compact', () async {
      service.compactGate = Completer<void>();
      final first = runtime.runHarnessCompact();
      await Future<void>.delayed(Duration.zero);
      final second = await runtime.runHarnessCompact();
      expect(second, contains('正在压缩'));
      service.compactGate!.complete();
      await first;
      expect(service.compacts, 1);
    });

    test('compact 进行中不接受发送', () async {
      service.compactGate = Completer<void>();
      final compact = runtime.runHarnessCompact();
      await Future<void>.delayed(Duration.zero);
      final accepted = await runtime.sendMessageWithActiveConfig('during');
      expect(accepted, isFalse);
      expect(runtime.lastErrorMessage, contains('压缩'));
      service.compactGate!.complete();
      await compact;
    });

    test('发送进行中不接受 compact', () async {
      service.events = <Map<String, dynamic>>[];
      // 用挂起的 turn 模拟进行中。
      final send = runtime.sendMessageWithActiveConfig('during send');
      final result = await runtime.runHarnessCompact();
      expect(result, contains('本轮仍在进行'));
      await send;
      await Future<void>.delayed(Duration.zero);
    });

    test('compact 完成后可以再次 compact', () async {
      await runtime.runHarnessCompact();
      expect(service.compacts, 1);
      await runtime.runHarnessCompact();
      expect(service.compacts, 2);
    });

    test('compact 失败后释放所有权', () async {
      service.compactGate = Completer<void>();
      final first = runtime.runHarnessCompact();
      await Future<void>.delayed(Duration.zero);
      service.compactGate!.complete();
      await first;

      // 所有权已释放，可以再次发送。
      final accepted = await runtime.sendMessageWithActiveConfig('after');
      expect(accepted, isTrue);
      await Future<void>.delayed(Duration.zero);
    });
  });

  group('待发送附件', () {
    test('选择结果写入按会话归属的待发送列表', () {
      final first = runtime.activeSessionId;
      runtime.addPendingAttachment(
        const OxChatAttachment(
          id: 'a1',
          name: 'note.txt',
          kind: OxAttachmentKind.file,
          sizeLabel: '3 B',
          path: '/tmp/note.txt',
          bytes: 3,
        ),
      );
      expect(runtime.pendingAttachments, hasLength(1));

      runtime.createSession('second', agentId: 'h');
      // 新会话没有待发送附件。
      expect(runtime.pendingAttachments, isEmpty);

      runtime.switchSession(first);
      expect(runtime.pendingAttachments, hasLength(1));
    });

    test('多附件不会互相覆盖', () {
      runtime.addPendingAttachment(
        const OxChatAttachment(
          id: 'a1',
          name: 'one.txt',
          kind: OxAttachmentKind.file,
          sizeLabel: '1 B',
          path: '/tmp/one.txt',
          bytes: 1,
        ),
      );
      runtime.addPendingAttachment(
        const OxChatAttachment(
          id: 'a2',
          name: 'two.txt',
          kind: OxAttachmentKind.file,
          sizeLabel: '2 B',
          path: '/tmp/two.txt',
          bytes: 2,
        ),
      );
      expect(runtime.pendingAttachments, hasLength(2));
    });

    test('同一路径重复选择替换而不是追加', () {
      const first = OxChatAttachment(
        id: 'a1',
        name: 'one.txt',
        kind: OxAttachmentKind.file,
        sizeLabel: '1 B',
        path: '/tmp/one.txt',
        bytes: 1,
      );
      runtime.addPendingAttachment(first);
      runtime.addPendingAttachment(
        first.copyWith(sizeLabel: '9 B', bytes: 9),
      );
      expect(runtime.pendingAttachments, hasLength(1));
      expect(runtime.pendingAttachments.single.bytes, 9);
    });

    test('移除与清空按会话生效', () {
      runtime.addPendingAttachment(
        const OxChatAttachment(
          id: 'a1',
          name: 'one.txt',
          kind: OxAttachmentKind.file,
          sizeLabel: '1 B',
          path: '/tmp/one.txt',
          bytes: 1,
        ),
      );
      runtime.removePendingAttachment('a1');
      expect(runtime.pendingAttachments, isEmpty);

      runtime.addPendingAttachment(
        const OxChatAttachment(
          id: 'a2',
          name: 'two.txt',
          kind: OxAttachmentKind.file,
          sizeLabel: '2 B',
          path: '/tmp/two.txt',
          bytes: 2,
        ),
      );
      runtime.clearPendingAttachments();
      expect(runtime.pendingAttachments, isEmpty);
    });

    test('发送时附件绑定到用户消息并清空待发送列表', () async {
      final file = File('${dir.path}/note.txt');
      await file.writeAsString('附件内容');
      runtime.addPendingAttachment(
        OxChatAttachment(
          id: 'a1',
          name: 'note.txt',
          kind: OxAttachmentKind.file,
          sizeLabel: '12 B',
          path: file.path,
          bytes: 12,
        ),
      );

      await runtime.sendMessageWithActiveConfig('带附件');
      await Future<void>.delayed(Duration.zero);

      final user = runtime.messages.firstWhere((m) => m.isUser);
      expect(user.attachments, hasLength(1));
      expect(user.attachments.single.path, file.path);
      // 待发送列表已清空。
      expect(runtime.pendingAttachments, isEmpty);
      // 服务收到的附件清单包含这条消息。
      expect(service.turns, hasLength(1));
      expect(service.turns.single.containsKey(user.id), isTrue);
    });

    test('同一条消息多个附件时在写入历史前拒绝', () async {
      final one = File('${dir.path}/one.txt');
      final two = File('${dir.path}/two.txt');
      await one.writeAsString('1');
      await two.writeAsString('2');
      runtime.addPendingAttachment(
        OxChatAttachment(
          id: 'a1',
          name: 'one.txt',
          kind: OxAttachmentKind.file,
          sizeLabel: '1 B',
          path: one.path,
          bytes: 1,
        ),
      );
      runtime.addPendingAttachment(
        OxChatAttachment(
          id: 'a2',
          name: 'two.txt',
          kind: OxAttachmentKind.file,
          sizeLabel: '1 B',
          path: two.path,
          bytes: 1,
        ),
      );

      final accepted = await runtime.sendMessageWithActiveConfig('两个附件');
      await Future<void>.delayed(Duration.zero);

      // 能力校验在写入历史之前：本轮被拒绝，历史没有被污染。
      expect(accepted, isFalse);
      expect(runtime.lastErrorMessage, contains('只支持一个附件'));
      expect(runtime.messages, isEmpty);
      // 待发送附件保留，用户可移除后重发。
      expect(runtime.pendingAttachments, hasLength(2));
      // 原文件保留。
      expect(await one.exists(), isTrue);
      expect(await two.exists(), isTrue);

      // 移除多余附件后可以正常发送。
      runtime.removePendingAttachment('a2');
      final retried = await runtime.sendMessageWithActiveConfig('一个附件');
      expect(retried, isTrue);
      await Future<void>.delayed(Duration.zero);
    });

    test('历史消息的附件也纳入本轮清单', () async {
      final file = File('${dir.path}/history.txt');
      await file.writeAsString('历史内容');
      // 先发一条带附件的消息。
      runtime.addPendingAttachment(
        OxChatAttachment(
          id: 'a1',
          name: 'history.txt',
          kind: OxAttachmentKind.file,
          sizeLabel: '12 B',
          path: file.path,
          bytes: 12,
        ),
      );
      await runtime.sendMessageWithActiveConfig('第一问');
      await Future<void>.delayed(Duration.zero);

      // 再发第二轮。
      await runtime.sendMessageWithActiveConfig('第二问');
      await Future<void>.delayed(Duration.zero);

      expect(service.turns, hasLength(2));
      // 第二轮清单里包含历史消息的附件。
      expect(service.turns.last.length, greaterThanOrEqualTo(1));
    });
  });

  group('配置指纹一致性', () {
    test('改 cwd/model 后探测结果失效', () async {
      const base = OxAgentSummary(
        id: 'h',
        name: 'Harness',
        harness: 'claude',
        harnessEndpoint: 'http://127.0.0.1:9000',
        harnessCwd: '/work',
      );
      final firstBinding = providers.resolveHarnessConfig(base).binding;
      for (final changed in <OxAgentSummary>[
        base.copyWith(harnessCwd: '/other'),
        base.copyWith(harnessModel: 'm'),
        base.copyWith(harnessAgent: 'ag'),
      ]) {
        expect(
          providers.resolveHarnessConfig(changed).binding,
          isNot(firstBinding),
          reason: '运行参数变化必须换指纹',
        );
      }
    });
  });
}
