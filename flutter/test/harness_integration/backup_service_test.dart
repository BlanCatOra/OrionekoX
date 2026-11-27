import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';

void main() {
  group('备份服务', () {
    late Map<String, dynamic> state;
    late OxBackupService service;

    setUp(() {
      state = <String, dynamic>{
        'theme': 'paperInk',
        'fontScale': 1.0,
        'agents': <dynamic>[
          <String, dynamic>{'id': 'a1', 'name': 'Agent 一'},
          <String, dynamic>{'id': 'a2', 'name': 'Agent 二'},
        ],
        'providers': <dynamic>[
          <String, dynamic>{'id': 'p1', 'name': 'Provider 一'},
        ],
        'memoryStore': <String, dynamic>{
          'agents': <String, dynamic>{
            'a1': <dynamic>[
              <String, dynamic>{'id': 'm1', 'content': '记忆一'},
            ],
            'a2': <dynamic>[
              <String, dynamic>{'id': 'm2', 'content': '记忆二'},
            ],
          },
        },
      };
      service = OxBackupService(readState: () => state);
    });

    test('全部范围导出包含完整状态', () {
      final snapshot = service.exportSnapshot(OxBackupScope.all);
      expect(snapshot['format'], 'orionekox.backup');
      expect(snapshot['scope'], 'all');
      final data = snapshot['data'] as Map<String, dynamic>;
      expect(data['agents'], hasLength(2));
    });

    test('仅设置范围只含设置键', () {
      final snapshot = service.exportSnapshot(OxBackupScope.settingsOnly);
      final data = snapshot['data'] as Map<String, dynamic>;
      expect(data.containsKey('theme'), isTrue);
      expect(data.containsKey('fontScale'), isTrue);
      expect(data.containsKey('agents'), isFalse);
      expect(data.containsKey('memoryStore'), isFalse);
    });

    test('指定 Agent 范围只含该 Agent', () {
      final snapshot =
          service.exportSnapshot(OxBackupScope.selectedAgent, agentId: 'a1');
      expect(snapshot['agentId'], 'a1');
      final data = snapshot['data'] as Map<String, dynamic>;
      final agents = data['agents'] as List<dynamic>;
      expect(agents, hasLength(1));
      expect((agents.single as Map)['id'], 'a1');

      final memory = data['memoryStore'] as Map<String, dynamic>;
      final memAgents = memory['agents'] as Map<String, dynamic>;
      expect(memAgents.keys, <String>['a1']);
    });

    test('导出为 JSON 字符串可解析', () {
      final json = service.exportJson(OxBackupScope.all);
      final decoded = jsonDecode(json) as Map<String, dynamic>;
      expect(decoded['format'], 'orionekox.backup');
    });

    test('预检：空内容拒绝', () {
      final result = service.preflight('');
      expect(result.ok, isFalse);
      expect(result.message, contains('为空'));
    });

    test('预检：非法 JSON 拒绝', () {
      final result = service.preflight('{not json');
      expect(result.ok, isFalse);
      expect(result.message, contains('JSON'));
    });

    test('预检：非本应用备份拒绝', () {
      final result = service.preflight(jsonEncode(<String, dynamic>{'x': 1}));
      expect(result.ok, isFalse);
      expect(result.message, contains('不是本应用'));
    });

    test('预检：缺数据段拒绝', () {
      final result = service.preflight(
        jsonEncode(<String, dynamic>{'format': 'orionekox.backup'}),
      );
      expect(result.ok, isFalse);
      expect(result.message, contains('数据段'));
    });

    test('预检：统计冲突与保留', () {
      final backup = jsonEncode(<String, dynamic>{
        'format': 'orionekox.backup',
        'version': 1,
        'data': <String, dynamic>{
          'agents': <dynamic>[
            <String, dynamic>{'id': 'a1', 'name': '覆盖一'}, // 冲突
            <String, dynamic>{'id': 'a3', 'name': '新增三'}, // 备份新增
            <String, dynamic>{'name': '缺 id'}, // 缺失
          ],
        },
      });
      final result = service.preflight(backup);
      expect(result.ok, isTrue);
      expect(result.conflicts, 1);
      expect(result.preservedLocal, 1);
      expect(result.missingSources, 1);
      expect(result.entries, 3);
      expect(result.needsConfirmation, isTrue);
    });

    test('预检：无冲突时不需要确认', () {
      final backup = jsonEncode(<String, dynamic>{
        'format': 'orionekox.backup',
        'version': 1,
        'data': <String, dynamic>{
          'agents': <dynamic>[
            <String, dynamic>{'id': 'a9', 'name': '全新'},
          ],
        },
      });
      final result = service.preflight(backup);
      expect(result.ok, isTrue);
      expect(result.conflicts, 0);
      expect(result.preservedLocal, 2);
      expect(result.needsConfirmation, isFalse);
    });

    test('合并：冲突以备份为准，本地新增保留', () {
      final backup = jsonEncode(<String, dynamic>{
        'format': 'orionekox.backup',
        'version': 1,
        'data': <String, dynamic>{
          'agents': <dynamic>[
            <String, dynamic>{'id': 'a1', 'name': '覆盖后的一'},
            <String, dynamic>{'id': 'a3', 'name': '新增三'},
          ],
        },
      });
      final merged = service.merge(backup);
      final agents = merged['agents'] as List<dynamic>;
      final byId = <String, dynamic>{
        for (final a in agents) (a as Map)['id'].toString(): a,
      };
      expect((byId['a1'] as Map)['name'], '覆盖后的一');
      expect((byId['a2'] as Map)['name'], 'Agent 二'); // 本地保留
      expect((byId['a3'] as Map)['name'], '新增三');
    });

    test('合并：非法内容抛 FormatException', () {
      expect(
        () => service.merge('{bad'),
        throwsA(isA<FormatException>()),
      );
    });

    test('合并：缺数据段抛 FormatException', () {
      expect(
        () => service.merge(
          jsonEncode(<String, dynamic>{'format': 'orionekox.backup'}),
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('范围枚举回退到全部', () {
      expect(OxBackupScope.fromKey('unknown'), OxBackupScope.all);
      expect(OxBackupScope.fromKey(null), OxBackupScope.all);
      expect(OxBackupScope.fromKey('settingsOnly'), OxBackupScope.settingsOnly);
    });
  });

  group('备份服务与全局状态', () {
    late Directory dir;
    late OxAppProviders providers;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('backup_service_');
      providers = OxAppProviders(
        persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
      );
    });

    tearDown(() async {
      providers.dispose();
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('导出读取真实持久化状态', () {
      providers.persistNow();
      final json = providers.backupService.exportJson(OxBackupScope.all);
      final decoded = jsonDecode(json) as Map<String, dynamic>;
      expect(decoded['format'], 'orionekox.backup');
      final data = decoded['data'] as Map<String, dynamic>;
      // 真实状态里至少有 agents 与 providers。
      expect(data.containsKey('agents'), isTrue);
      expect(data.containsKey('providers'), isTrue);
    });

    test('导出-预检往返：自己的备份可被识别', () {
      providers.persistNow();
      final json = providers.backupService.exportJson(OxBackupScope.all);
      final result = providers.backupService.preflight(json);
      expect(result.ok, isTrue);
      expect(result.entries, greaterThan(0));
    });

    test('仅设置导出可被预检接受', () {
      providers.persistNow();
      final json =
          providers.backupService.exportJson(OxBackupScope.settingsOnly);
      final result = providers.backupService.preflight(json);
      expect(result.ok, isTrue);
    });

    const agent = OxAgentSummary(id: 'catalog', name: '目录助手');
    const catalogRule = OxPromptModule(
      id: 'catalog-order',
      title: '目录顺序',
      category: '资料',
      description: '默认排列方式',
      content: '按出版年份排序。',
    );
    const draftRule = OxPromptModule(
      id: 'catalog-notes',
      title: '附注',
      category: '资料',
      content: '列出馆藏数量。',
      enabled: false,
    );

    Future<OxAgentSummary> reopenAgent() async {
      final fresh = OxAppProviders(
        persistence: OxPersistenceService(
          filePath: providers.persistence!.filePath,
        ),
      );
      addTearDown(fresh.dispose);
      await fresh.restoreFromDiskAsync();
      return fresh.resolveAgent(agent.id);
    }

    test('旧备份缺少模块字段时恢复角色设定并保留已保存的模块', () async {
      providers.upsertAgent(agent);
      expect(
        await providers.saveAgentPromptModule(agent.id, catalogRule),
        isTrue,
      );
      expect(await providers.saveAgentPromptModule(agent.id, draftRule), isTrue);
      final legacy = jsonEncode({
        'format': 'orionekox.backup',
        'version': 1,
        'scope': 'selectedAgent',
        'agentId': agent.id,
        'data': {
          'agents': [
            {'id': agent.id, 'name': '归档助手', 'systemPrompt': '整理馆藏。'},
          ],
        },
      });

      expect(providers.backupService.preflight(legacy).conflicts, 1);
      await providers.importBackupJson(legacy);
      final restored = await reopenAgent();
      expect(restored.name, '归档助手');
      expect(restored.systemPrompt, '整理馆藏。');
      expect(restored.promptModules.map((m) => m.toJson()), [
        catalogRule.toJson(),
        draftRule.toJson(),
      ]);
    });

    for (final scope in [OxBackupScope.all, OxBackupScope.selectedAgent]) {
      test('备份范围「${scope.label}」可恢复空列表和指定模块列表', () async {
        providers.upsertAgent(agent);
        String export() =>
            providers.backupService.exportJson(scope, agentId: agent.id);

        final empty = export();
        final emptyData = jsonDecode(empty)['data']['agents'] as List;
        final archived = emptyData.singleWhere((a) => a['id'] == agent.id);
        expect(archived['promptModules'], <Object?>[]);

        expect(
          await providers.saveAgentPromptModule(agent.id, draftRule),
          isTrue,
        );
        final populated = export();
        expect(
          await providers.setPromptModuleEnabled(
            draftRule.id,
            true,
            agentId: agent.id,
          ),
          isTrue,
        );
        expect(
          await providers.saveAgentPromptModule(agent.id, catalogRule),
          isTrue,
        );
        await providers.importBackupJson(populated);
        expect(
          (await reopenAgent()).promptModules.single.toJson(),
          draftRule.toJson(),
        );

        await providers.importBackupJson(empty);
        expect((await reopenAgent()).promptModules, isEmpty);
      });
    }
  });
}
