import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/tools/ox_tool_executor.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';

/// 工具执行链：策略判定、内置处理器、MCP 通道、结果回传。
void main() {
  OxToolSpec spec(
    String name, {
    OxToolPolicy policy = OxToolPolicy.auto,
    bool enabled = true,
  }) {
    return OxToolSpec(
      name: name,
      description: '',
      source: OxToolSource.builtin,
      policy: policy,
      enabled: enabled,
    );
  }

  group('未登记工具', () {
    test('未登记的工具直接失败，不猜测', () async {
      final registry = OxToolRegistry();
      final executor = OxToolExecutor(registry: registry);
      final r = await executor.execute(callId: 'c1', toolName: 'not-registered');
      expect(r.ok, isFalse);
      expect(r.error, contains('未登记'));
      expect(r.output, isEmpty);
    });
  });

  group('策略判定', () {
    test('被禁用的工具返回拒绝原因，不执行', () async {
      final registry = OxToolRegistry();
      registry.upsert(spec('blocked', enabled: false));
      var called = false;
      final executor = OxToolExecutor(registry: registry)
        ..registerHandler('blocked', (_) async {
          called = true;
          return 'should not run';
        });

      final r = await executor.execute(callId: 'c1', toolName: 'blocked');
      expect(r.ok, isFalse);
      expect(r.denied, isTrue);
      expect(r.deniedReason, isNotEmpty);
      expect(called, isFalse, reason: '被拒绝的工具不应执行');
    });

    test('需要确认的工具在未确认时不执行', () async {
      final registry = OxToolRegistry();
      registry.upsert(spec('risky', policy: OxToolPolicy.ask));
      var called = false;
      final executor = OxToolExecutor(registry: registry)
        ..registerHandler('risky', (_) async {
          called = true;
          return 'done';
        });

      final r = await executor.execute(callId: 'c1', toolName: 'risky');
      expect(r.ok, isFalse);
      expect(r.needsConfirmation, isTrue);
      expect(called, isFalse, reason: '未确认的工具不应执行');
    });

    test('确认后执行需要确认的工具', () async {
      final registry = OxToolRegistry();
      registry.upsert(spec('risky', policy: OxToolPolicy.ask));
      final executor = OxToolExecutor(registry: registry)
        ..registerHandler('risky', (_) async => 'done');

      final r = await executor.execute(
        callId: 'c1',
        toolName: 'risky',
        confirmed: true,
      );
      expect(r.ok, isTrue);
      expect(r.output, 'done');
    });
  });

  group('内置处理器', () {
    test('自动策略的工具直接执行并回传结果', () async {
      final registry = OxToolRegistry();
      registry.upsert(spec('echo'));
      final executor = OxToolExecutor(registry: registry)
        ..registerHandler('echo', (args) async => 'echo:${args['text']}');

      final r = await executor.execute(
        callId: 'c1',
        toolName: 'echo',
        arguments: {'text': 'hi'},
      );
      expect(r.ok, isTrue);
      expect(r.output, 'echo:hi');
      expect(r.callId, 'c1');
    });

    test('处理器抛异常时按失败上报，不吞掉', () async {
      final registry = OxToolRegistry();
      registry.upsert(spec('boom'));
      final executor = OxToolExecutor(registry: registry)
        ..registerHandler('boom', (_) async => throw StateError('炸了'));

      final r = await executor.execute(callId: 'c1', toolName: 'boom');
      expect(r.ok, isFalse);
      expect(r.error, contains('炸了'));
    });
  });

  group('无执行通道', () {
    test('既无处理器也无 MCP 时如实报错', () async {
      final registry = OxToolRegistry();
      registry.upsert(spec('orphan'));
      final executor = OxToolExecutor(registry: registry);

      final r = await executor.execute(callId: 'c1', toolName: 'orphan');
      expect(r.ok, isFalse);
      expect(r.error, contains('没有可用执行通道'));
    });

    test('MCP 未连接时 tools/list 返回空列表，不抛异常', () async {
      final registry = OxToolRegistry();
      final executor = OxToolExecutor(registry: registry);
      final tools = await executor.listMcpTools();
      expect(tools, isEmpty);
    });
  });

  group('结果序列化', () {
    test('成功结果带 callId 与 output', () {
      const r = OxToolExecutionResult(
        callId: 'c1',
        toolName: 'echo',
        ok: true,
        output: 'hi',
      );
      final json = r.toJson();
      expect(json['callId'], 'c1');
      expect(json['toolName'], 'echo');
      expect(json['ok'], isTrue);
      expect(json['output'], 'hi');
      expect(json.containsKey('error'), isFalse);
    });

    test('拒绝结果带 deniedReason', () {
      const r = OxToolExecutionResult(
        callId: 'c1',
        toolName: 'blocked',
        ok: false,
        deniedReason: '已禁用',
      );
      final json = r.toJson();
      expect(json['deniedReason'], '已禁用');
      expect(r.denied, isTrue);
    });

    test('待确认结果带 needsConfirmation', () {
      const r = OxToolExecutionResult(
        callId: 'c1',
        toolName: 'risky',
        ok: false,
        needsConfirmation: true,
      );
      final json = r.toJson();
      expect(json['needsConfirmation'], isTrue);
    });
  });
}
