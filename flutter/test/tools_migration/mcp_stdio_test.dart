import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_mcp_process_service.dart';

void main() {
  late Directory directory;
  setUp(() => directory = Directory.systemTemp.createTempSync('mcp_stdio_'));
  tearDown(() => directory.deleteSync(recursive: true));
  final fixture = File('test/fixtures/mcp/calendar_server.py').absolute.path;
  OxMcpProcessService server(String era, {String label = '公历'}) {
    final service = OxMcpProcessService(
      command: 'python3',
      arguments: [fixture, era, '${directory.path}/$label'],
      environment: {'CALENDAR_NAME': label},
      probeTimeout: const Duration(milliseconds: 160),
    );
    addTearDown(service.stop);
    return service;
  }

  List<Map> journal(String label) =>
      File('${directory.path}/$label')
          .readAsLinesSync()
          .map((s) => jsonDecode(s) as Map)
          .toList();

  for (final era in ['modern', 'legacy', 'silent']) {
    test('$era 真进程协商、分页并传递参数、文本、结构化结果和错误', () async {
      final s = server(era);
      expect(await Future.wait([s.start(), s.start()]), [true, true]);
      expect(s.protocolVersion, era == 'modern' ? '2026-07-28' : '2025-11-25');
      final tools = await s.listTools();
      expect(tools.map((t) => t['name']), ['weekday', 'edition']);
      expect(tools.first['inputSchema']['required'], ['date']);
      final reply = await s.callTool('weekday', {'date': '2024-01-05'});
      expect(reply.isError, isFalse);
      expect(jsonDecode(reply.content)['structuredContent'], {'weekday': 5});
      final error = await s.callTool('weekday', {'bad': true});
      expect(error, (isError: true, content: '无效日期'));
      await expectLater(
        s.callTool('weekday', {'rpcError': true}),
        throwsA(
          isA<OxMcpProtocolException>().having((e) => e.code, 'code', -32602),
        ),
      );
      await expectLater(
        s.callTool('weekday', {'inputRequired': true}),
        throwsA(isA<OxMcpProtocolException>()),
      );
      final calls = journal('公历');
      expect(calls.map((r) => r['pid']).toSet(), hasLength(1));
      expect(calls.map((r) => r['method']), [
        'server/discover',
        if (era != 'modern') ...['initialize', 'notifications/initialized'],
        'tools/list',
        'tools/list',
        'tools/call',
        'tools/call',
        'tools/call',
        'tools/call',
      ]);
      expect(
        calls
            .where((r) => r['method'] == 'tools/list')
            .last['params']['cursor'],
        'more',
      );
    });
  }
  test('不兼容的现代协议与未提供工具能力的服务分别处理', () async {
    final bad = server('unsupported', label: '新协议');
    expect(await bad.start(), false);
    expect(bad.status, OxMcpProcessStatus.crashed);
    expect(journal('新协议').map((r) => r['method']), ['server/discover']);
    final none = server('no_tools', label: '无工具');
    expect(await none.start(), true);
    expect(await none.listTools(), isEmpty);
    // 初始化通知没有响应。待服务进程读完管道，再核对它实际收到的消息。
    await none.stop();
    expect(journal('无工具').map((r) => r['method']), [
      'server/discover',
      'initialize',
      'notifications/initialized',
    ]);
  });
  test('连续的不同游标共享读取整份清单的超时时间', () async {
    final s = server('many_pages');
    expect(await s.start(), isTrue);
    await expectLater(
      s.listTools(timeout: const Duration(milliseconds: 145)),
      throwsA(isA<TimeoutException>()),
    );
    final pages = journal('公历')
        .where((r) => r['method'] == 'tools/list')
        .length;
    expect(pages, greaterThan(1));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(
      journal('公历').where((r) => r['method'] == 'tools/list'),
      hasLength(pages),
    );
  });

  test('在容器准备期间停用会取消启动，恢复授权后可以正常连接', () async {
    final entered = Completer<void>(), release = Completer<void>();
    var launches = 0;
    final service = OxMcpProcessService(
      command: 'python3',
      arguments: [fixture, 'modern', '${directory.path}/prepare'],
      prepare: (command, arguments, environment) async {
        if (!entered.isCompleted) entered.complete();
        await release.future;
        return (
          command: command,
          arguments: arguments,
          environment: environment,
        );
      },
      launch: (command, arguments, environment) {
        launches++;
        return OxMcpProcessService.launchDesktop(
          command,
          arguments,
          environment,
        );
      },
    );
    addTearDown(service.stop);
    final first = service.start();
    await entered.future;
    await service.stop();
    release.complete();
    expect(await first, isFalse);
    expect(launches, 0);
    expect(File('${directory.path}/prepare').existsSync(), isFalse);
    expect(await service.start(), isTrue);
    expect(launches, 1);
    expect(journal('prepare').single['method'], 'server/discover');
  });

  test('停用等待系统已启动的旧进程，并保留同时建立的新连接', () async {
    final submitted = Completer<Process>(), release = Completer<void>();
    final service = OxMcpProcessService(
      command: 'python3',
      arguments: [fixture, 'modern', '${directory.path}/overlap'],
      launch: (command, arguments, environment) async {
        final process = await OxMcpProcessService.launchDesktop(
          command,
          arguments,
          environment,
        );
        if (!submitted.isCompleted) {
          submitted.complete(process);
          await release.future;
        }
        return process;
      },
    );
    addTearDown(service.stop);
    final starting = service.start();
    final old = await submitted.future;
    var stopped = false;
    final stopping = service.stop().then((_) => stopped = true);
    expect(await service.start(), isTrue);
    expect(stopped, isFalse);
    release.complete();
    await stopping;
    expect(await starting, isFalse);
    await old.exitCode.timeout(const Duration(seconds: 1));
    expect(service.status, OxMcpProcessStatus.running);
    expect((await service.listTools()).first['name'], 'weekday');
    expect(journal('overlap').map((row) => row['pid']).toSet(), hasLength(1));
  });

  test('收到输出 EOF 后停用会等旧进程退出，旧退出不会覆盖新连接', () async {
    final service = server('finish_cleanup');
    expect(await service.start(), isTrue);
    expect(await service.listTools(), isEmpty);
    final old = Directory('/proc/${journal('公历').first['pid']}');
    for (
      var attempt = 0;
      attempt < 100 && service.status == OxMcpProcessStatus.running;
      attempt++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(service.status, OxMcpProcessStatus.crashed);
    expect(old.existsSync(), isTrue);
    final stopping = service.stop();
    expect(await service.start(), isTrue);
    await stopping;
    expect(old.existsSync(), isFalse);
    expect(service.status, OxMcpProcessStatus.running);
    expect(service.lastExitCode, isNull);
  }, skip: !Platform.isLinux);

  test('超时、停止、跨进程迟到回复、崩溃与双服务器各自结束', () async {
    final a = server('modern', label: '甲'), b = server('legacy', label: '乙');
    await Future.wait([a.start(), b.start()]);
    await expectLater(
      a.callTool('weekday', {
        'delay': 0.16,
      }, timeout: const Duration(milliseconds: 45)),
      throwsA(isA<TimeoutException>()),
    );
    expect(
      (await b.callTool('weekday', {'date': '2024-01-05'})).content,
      contains('乙 星期5'),
    );
    final stale = a.callTool('weekday', {'delay': 0.45});
    final cancelled = expectLater(stale, throwsA(isA<StateError>()));
    await a.stop();
    await cancelled;
    expect(await a.restart(), true);
    expect(
      (await a.callTool('weekday', {'date': '2024-01-08'})).content,
      contains('甲 星期1'),
    );
    await expectLater(
      b.callTool('weekday', {'exit': true}),
      throwsA(isA<StateError>()),
    );
    expect(b.status, OxMcpProcessStatus.crashed);
    expect(a.status, OxMcpProcessStatus.running);
    expect(await b.restart(), true);
    expect((await b.listTools()).first['name'], 'weekday');
  });
}
