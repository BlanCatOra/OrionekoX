import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/tools/ox_mcp_chat_tools.dart';
import 'package:orionekox/core/services/tools/ox_mcp_server_config.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';

void main() {
  test('工具在执行中更新清单时保留其本次结果，下一次使用新的声明', () async {
    final root = Directory.systemTemp.createTempSync('mcp-list-change-');
    addTearDown(() => root.deleteSync(recursive: true));
    final registry = OxToolRegistry();
    final config = OxMcpServerConfig(
      id: 'calendar',
      name: '日历',
      command: 'python3',
      arguments: [
        File('test/fixtures/mcp/calendar_server.py').absolute.path,
        'legacy',
        '${root.path}/events',
      ],
      launchGrant: OxMcpServerConfig.newGrant(),
      agentIds: {'owner'},
    );
    final mcp = OxMcpChatTools(
      registry,
      configs: () => [config],
      onChanged: () {},
    );
    addTearDown(mcp.dispose);
    await mcp.prepare('owner');
    final first = registry.tools.singleWhere((t) => t.remoteName == 'weekday');
    final result = await mcp.call(first, {
      'date': '2024-01-05',
      'announce': true,
    }, 'owner');
    expect(result.isError, isFalse);
    expect(jsonDecode(result.content)['structuredContent']['weekday'], 5);
    expect(mcp.available(first, 'owner'), isFalse);
    await mcp.prepare('owner');
    final second = registry.tools.singleWhere((t) => t.remoteName == 'weekday');
    expect(second.name, isNot(first.name));
    expect(
      second.inputSchema['properties']['date']['description'],
      'Revised ISO calendar date',
    );
    await expectLater(mcp.call(first, {}, 'owner'), throwsStateError);
    final calls = File('${root.path}/events')
        .readAsLinesSync()
        .map(jsonDecode)
        .where((r) => r['method'] == 'tools/call');
    expect(calls, hasLength(1));
  });
  test('重读共享服务器时沿用已验证清单，停用立即撤回且另一服务器可继续工作', () async {
    final root = Directory.systemTemp.createTempSync('mcp-refresh-');
    final gate = File('${root.path}/pause');
    final waiting = File('${gate.path}.waiting');
    final registry = OxToolRegistry();
    final configs = [
      for (final id in ['shared', 'other'])
        OxMcpServerConfig(
          id: id,
          name: id,
          command: 'python3',
          arguments: [
            File('test/fixtures/mcp/calendar_server.py').absolute.path,
            'legacy',
            '${root.path}/$id.journal',
          ],
          env: {if (id == 'shared') 'CALENDAR_RELIST_GATE': gate.path},
          agentIds: {'A', 'B'},
          launchGrant: OxMcpServerConfig.newGrant(),
        ),
    ];
    final mcp = OxMcpChatTools(
      registry,
      configs: () => configs,
      onChanged: () {},
    );
    addTearDown(() {
      mcp.dispose();
      if (root.existsSync()) root.deleteSync(recursive: true);
    });
    await mcp.prepare('A');
    OxToolSpec weekday(String id) => registry.tools.singleWhere(
      (t) => t.server == id && t.remoteName == 'weekday',
    );
    final shared = weekday('shared'), other = weekday('other');
    Future<void> waitForList() async {
      for (var i = 0; i < 200; i++) {
        if (waiting.existsSync()) return;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      fail('服务器未收到清单请求');
    }

    final args = {'date': '2024-01-05'};
    gate.writeAsStringSync('wait');
    final first = mcp.connect('shared', retry: true);
    await waitForList();
    expect(mcp.available(shared, 'B'), isTrue);
    final accepted = mcp.call(shared, args, 'B');
    expect((await mcp.call(other, args, 'B')).isError, isFalse);
    gate.deleteSync();
    expect(await first, isTrue);
    expect((await accepted).isError, isFalse);
    waiting.deleteSync();
    gate.writeAsStringSync('wait');
    final second = mcp.connect('shared', retry: true);
    await waitForList();
    configs[0] = configs[0].copyWith(enabled: false, launchGrant: '');
    mcp.configurationChanged();
    expect(mcp.available(shared, 'A'), isFalse);
    expect(mcp.available(shared, 'B'), isFalse);
    await expectLater(mcp.call(shared, args, 'B'), throwsStateError);
    gate.deleteSync();
    expect(await second, isFalse);
    expect((await mcp.call(other, args, 'A')).isError, isFalse);
    int calls(String id) =>
        File('${root.path}/$id.journal')
            .readAsLinesSync()
            .map(jsonDecode)
            .where((e) => e['method'] == 'tools/call')
            .length;
    expect(calls('shared'), 1);
    expect(calls('other'), 2);
  });
}
