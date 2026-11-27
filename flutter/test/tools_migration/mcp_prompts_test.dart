import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_mcp_process_service.dart';
import 'package:orionekox/core/services/tools/ox_mcp_chat_tools.dart';
import 'package:orionekox/core/services/tools/ox_mcp_server_config.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';

void main() {
  test('仅提供工具的旧服务器保持连接，不请求模板清单', () async {
    final root = Directory.systemTemp.createTempSync('mcp-tools-only-');
    addTearDown(() => root.deleteSync(recursive: true));
    final journal = File('${root.path}/calls');
    final process = OxMcpProcessService(
      command: 'python3',
      arguments: [
        File('test/fixtures/mcp/calendar_server.py').absolute.path,
        'legacy',
        journal.path,
      ],
    );
    addTearDown(process.stop);
    expect(await process.start(), isTrue);
    expect(process.supportsPrompts, isFalse);
    expect(await process.listPrompts(), isEmpty);
    expect((await process.listTools()).map((row) => row['name']), [
      'weekday',
      'edition',
    ]);
    expect(journal.readAsStringSync(), isNot(contains('prompts/list')));
  });

  for (final mode in ['modern', 'legacy']) {
    test('$mode 已授权连接分页读取模板，预览保留原角色，草稿只收用户文本', () async {
      final root = Directory.systemTemp.createTempSync('mcp-prompts-');
      final journal = File('${root.path}/calls');
      addTearDown(() => root.deleteSync(recursive: true));
      final config = OxMcpServerConfig(
        id: 'field',
        name: '田野笔记',
        command: 'python3',
        arguments: [
          File('test/fixtures/mcp/prompt_server.py').absolute.path,
          mode,
          journal.path,
        ],
        agentIds: {'heron'},
        launchGrant: OxMcpServerConfig.newGrant(),
      );
      var configs = [config];
      final tools = OxMcpChatTools(
        OxToolRegistry(),
        configs: () => configs,
        onChanged: () {},
      );
      addTearDown(tools.dispose);
      expect(tools.promptServers('heron'), isEmpty);
      expect(journal.existsSync(), isFalse);
      expect(await tools.connect(config.id), isTrue);
      final server = tools.promptServers('heron').single,
          process = server.process;
      expect(tools.promptServers('other'), isEmpty);
      expect(process.supportsTools, isFalse);
      final prompts = await process.listPrompts();
      expect(prompts.map((p) => p.name), ['visit', 'quiet']);
      final prompt = prompts.first;
      expect(prompt.title, '参访提纲');
      expect(prompt.arguments.map((a) => a.required), [true, false]);
      await expectLater(
        process.getPrompt(prompt, {}),
        throwsA(isA<OxMcpProtocolException>()),
      );
      final preview = await process.getPrompt(prompt, {'place': '白鹭湾'});
      expect(preview.messages.map((m) => m.role), [
        'assistant',
        'user',
        'user',
        'user',
      ]);
      expect(preview.messages.last.display, 'image/png');
      expect(preview.draftText, '参访 白鹭湾\n\n记录潮位');
      await expectLater(
        process.getPrompt(prompt, {'place': 'bad-role'}),
        throwsA(isA<OxMcpProtocolException>()),
      );
      if (mode == 'legacy') {
        final toolsRevision = process.catalogRevision,
            previous = process.promptRevision;
        await expectLater(
          process.getPrompt(prompt, {'place': 'refresh'}),
          throwsA(isA<OxMcpProtocolException>()),
        );
        expect(process.promptRevision, greaterThan(previous));
        expect(process.catalogRevision, toolsRevision);
      }
      final records = journal
          .readAsLinesSync()
          .map((line) => jsonDecode(line) as Map)
          .toList();
      expect(
        records.where(
          (m) => m['method'] == 'tools/list' || m['method'] == 'tools/call',
        ),
        isEmpty,
      );
      expect(records.where((m) => m['method'] == 'prompts/list'), hasLength(2));
      expect(
        records.firstWhere(
          (m) => m['method'] == 'prompts/get',
        )['params']['arguments'],
        {'place': '白鹭湾'},
      );
      configs = [config.copyWith(enabled: false, launchGrant: '')];
      tools.configurationChanged();
      expect(tools.canReadPrompts(server, 'heron'), isFalse);
      expect(tools.promptServers('heron'), isEmpty);
      await process.stop();
    });
  }
}
