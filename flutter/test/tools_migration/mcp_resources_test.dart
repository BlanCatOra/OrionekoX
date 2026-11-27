import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_mcp_process_service.dart';
import 'package:orionekox/core/services/tools/ox_mcp_chat_tools.dart';
import 'package:orionekox/core/services/tools/ox_mcp_server_config.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';

typedef _Fixture = ({
  OxMcpChatTools tools,
  OxMcpProcessService process,
  OxMcpServerConfig config,
  File journal,
});

Future<_Fixture> _connect(String mode, {bool toolsOnly = false}) async {
  final temp = Directory.systemTemp.createTempSync('ox-resource-');
  addTearDown(() => temp.deleteSync(recursive: true));
  final journal = File('${temp.path}/requests');
  final script = toolsOnly ? 'calendar_server' : 'resource_server';
  final config = OxMcpServerConfig(
    id: 'book',
    name: '书页',
    command: 'python3',
    arguments: [
      File('test/fixtures/mcp/$script.py').absolute.path,
      mode,
      journal.path,
    ],
    agentIds: {'reader'},
    launchGrant: OxMcpServerConfig.newGrant(),
  );
  final tools = OxMcpChatTools(
    OxToolRegistry(),
    configs: () => [config],
    onChanged: () {},
  );
  addTearDown(tools.dispose);
  expect(tools.resourceServers('reader'), isEmpty);
  expect(journal.existsSync(), isFalse);
  expect(await tools.connect(config.id), isTrue);
  final process = tools.catalog('book')!.process;
  addTearDown(process.stop);
  return (tools: tools, process: process, config: config, journal: journal);
}

List<Map> _rpc(File file, String method) => file
    .readAsLinesSync()
    .map((line) => jsonDecode(line) as Map)
    .where((packet) => packet['method'] == method)
    .toList();

void main() {
  for (final mode in ['modern', 'legacy']) {
    test('$mode 资源按 URI 分页，只有明确读取的资源产生内容请求', () async {
      final f = await _connect(mode);
      final p = f.process, server = f.tools.resourceServers('reader').single;
      expect(f.tools.resourceServers('guest'), isEmpty);
      expect(f.tools.canReadResources(server, 'guest'), isFalse);
      expect(f.tools.promptServers('reader'), isEmpty);
      expect(_rpc(f.journal, 'resources/list'), isEmpty);
      final items = await p.listResources();
      expect(items.length, 9);
      expect(items[1].title, items[2].title);
      expect(
        _rpc(f.journal, 'resources/list').last['params']['cursor'],
        'next/2',
      );
      expect(_rpc(f.journal, 'resources/read'), isEmpty);
      final parts = await p.readResource(items.first);
      expect(parts.map((c) => c.text), [' 原文\r\n', null, '末页']);
      expect(parts.map((c) => c.bytes), [9, 2, 6]);
      expect(parts[1].mimeType, 'image/png');
      expect(parts.last.uri, 'urn:book:end');
      final requests = _rpc(f.journal, 'resources/read');
      expect(requests, hasLength(1));
      expect(
        requests.single['params']['uri'],
        'https://example.invalid/notes?leaf=a%2Fb',
      );
      expect(_rpc(f.journal, 'tools/call'), isEmpty);
    });
  }

  test('未声明资源的旧服务器保留工具能力，不发资源 RPC', () async {
    final f = await _connect('legacy', toolsOnly: true);
    expect(f.tools.resourceServers('reader'), isEmpty);
    expect(await f.process.listResources(), isEmpty);
    expect(await f.process.listTools(), hasLength(2));
    expect(_rpc(f.journal, 'resources/list'), isEmpty);
  });

  test('相同 URI 的不同进程、已变更清单及重连都必须重新选择', () async {
    final a = await _connect('legacy'), b = await _connect('legacy');
    final first = await a.process.listResources();
    final second = await b.process.listResources();
    final error = throwsA(isA<OxMcpProtocolException>());
    await expectLater(b.process.readResource(first.first), error);
    expect(_rpc(b.journal, 'resources/read'), isEmpty);
    expect((await b.process.readResource(second.first)).first.text, ' 原文\r\n');
    final oldToolRevision = a.process.catalogRevision,
        oldPromptRevision = a.process.promptRevision;
    await expectLater(a.process.readResource(first[5]), error);
    expect(a.process.catalogRevision, oldToolRevision);
    expect(a.process.promptRevision, oldPromptRevision);
    await expectLater(a.process.readResource(first.first), error);
    expect(await b.process.restart(), isTrue);
    await expectLater(b.process.readResource(second.first), error);
    expect(_rpc(b.journal, 'resources/read'), hasLength(1));
  });

  test('预报大小、真实 UTF-8 字节、混合类型及多轮输入边界', () async {
    final f = await _connect('modern');
    final items = await f.process.listResources();
    final error = throwsA(isA<OxMcpProtocolException>());
    expect(items[2].exceedsPreviewLimit, isTrue);
    await expectLater(f.process.readResource(items[2]), error);
    expect(_rpc(f.journal, 'resources/read'), isEmpty);
    await expectLater(f.process.readResource(items[3]), error);
    await expectLater(
      f.process.readResource(items[6]),
      throwsA(
        isA<OxMcpProtocolException>().having((e) => e.code, 'code', -32002),
      ),
    );
    await expectLater(f.process.readResource(items[7]), error);
    await expectLater(f.process.readResource(items[8]), error);
    expect((await f.process.readResource(items[1])).single.text, isNull);
    final mixed = {
      'contents': [
        {'uri': 'urn:a', 'text': '册' * 10000},
        {'uri': 'urn:b', 'text': '文' * 12000},
      ],
    };
    expect(() => OxMcpResourceContent.parse(mixed), error);
  });

  test('过大资源帧在解析前断开，普通并发工具仍可返回大结果', () async {
    final f = await _connect('modern'), p = f.process;
    final items = await p.listResources();
    final tool = p.callTool('book', {});
    final cancelled = p.readResource(items.first, current: () => false);
    await expectLater(cancelled, throwsStateError);
    expect((await tool).content.length, 1024 * 1024 + 16);
    expect(_rpc(f.journal, 'resources/read'), isEmpty);
    final read = p.readResource(items[1]);
    final next = p.callTool('book', {});
    expect((await read).single.bytes, 2);
    expect((await next).content.length, 1024 * 1024 + 16);
    await expectLater(p.readResource(items[4]), throwsStateError);
    expect(p.status, OxMcpProcessStatus.crashed);
    expect(p.lastError, contains('1 MiB'));
  });
}
