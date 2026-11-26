import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/backup/ox_operit_role_importer.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';

const _archiveCard = <String, dynamic>{
  'id': 'role-01',
  'name': '文献助手',
  'description': '负责整理研究资料。',
  'characterSetting': '按来源组织材料。',
  'otherContentChat': '先列出处。',
  'otherContentVoice': '读出章节标题。',
  'advancedCustomPrompt': '保留作者和年份。',
  'openingStatement': '请提供要整理的资料。',
  'toolAccessConfig': <String, dynamic>{'all': true},
  'apiKey': 'sample-value',
};

const _promptTag = <String, dynamic>{
  'id': 'sources',
  'name': '引用规则',
  'description': '用于整理来源字段。',
  'promptContent': '列出来源名称和年份。',
  'tagType': 'FUNCTION',
};

String _batchExport(List<Object?> cards) => jsonEncode(<String, dynamic>{
  'characterCards': cards,
  'promptTags': <Object?>[],
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('读取 Operit 批量导出，跳过原厂角色、缺失名称和重复 ID', () {
    final source = _batchExport(<Object?>[
      <String, dynamic>{'id': 'default_character', 'name': 'Operit'},
      <String, dynamic>{'id': 'incomplete'},
      _archiveCard,
      <String, dynamic>{..._archiveCard, 'name': '同一来源'},
    ]);
    final plan = OxOperitRoleImporter.parseDocuments(<String>['\uFEFF$source']);

    expect(plan.skipped, 3);
    final card = plan.cards.single;
    expect(card.name, '文献助手');
    expect(card.id, matches(RegExp(r'^operit_card_[a-f0-9]{64}$')));
    expect(card.systemPrompt, contains('按来源组织材料。'));
    expect(card.systemPrompt, contains('## 对话风格\n先列出处。'));
    expect(card.systemPrompt, contains('## 语音风格\n读出章节标题。'));
    expect(card.systemPrompt, contains('## 补充提示词\n保留作者和年份。'));
    expect(card.systemPrompt, contains('## 开场白示例\n请提供要整理的资料。'));
    expect(card.systemPrompt, isNot(contains('sample-value')));
  });

  test('读取单卡 Tavern JSON 中的 Operit 扩展', () {
    final source = jsonEncode(<String, dynamic>{
      'spec': 'chara_card_v2',
      'data': <String, dynamic>{
        'name': '外层名称',
        'extensions': <String, dynamic>{
          'operit': <String, dynamic>{
            'schema': 'operit_character_card_v1',
            'character_card': <String, dynamic>{
              'name': '工单助手',
              'characterSetting': '逐项记录处理结果。',
              'otherContent': '使用简洁列表。',
            },
          },
        },
      },
    });
    final plan = OxOperitRoleImporter.parseDocuments(<String>[source, source]);
    expect(plan.cards.single.name, '工单助手');
    expect(plan.cards.single.systemPrompt, contains('使用简洁列表。'));
    expect(plan.skipped, 1);
  });

  test('读取 Operit2 旧版偏好 JSON，并与相同来源的角色去重', () {
    final preferences = jsonEncode(<String, dynamic>{
      '__operit_preferences_schema_version': '1',
      'character_card_list': '["default_character","role-01"]',
      'character_card_default_character_name': 'Operit',
      'character_card_role-01_name': '档案助手',
      'character_card_role-01_character_setting': '按时序整理档案。',
    });
    final plan = OxOperitRoleImporter.parseDocuments(<String>[
      preferences,
      _batchExport(<Object?>[_archiveCard]),
    ]);
    expect(plan.cards.single.name, '档案助手');
    expect(plan.cards.single.systemPrompt, '按时序整理档案。');
    expect(plan.skipped, 2);
  });

  test('读取 Operit2 当前角色与标签配置，按角色绑定独立保存', () {
    final cards = jsonEncode(<String, dynamic>{
      '__operit_preferences_schema_version': 2,
      'record_role-01': <String, dynamic>{
        ..._archiveCard,
        'attachedTagIds': <String>['sources'],
        'marks': '整理资料时可参考原目录。',
      },
      'record_role-02': <String, dynamic>{
        'name': '校对助手',
        'characterSetting': '核对拼写。',
      },
    });
    final tags = jsonEncode(<String, dynamic>{
      '__operit_preferences_schema_version': 2,
      'record_sources': _promptTag,
    });
    final plan = OxOperitRoleImporter.parseDocuments(<String>[cards, tags]);
    final card = plan.cards.first;
    final module = card.promptModules.first;
    expect(module.id, 'operit_tag_sources');
    expect(module.title, _promptTag['name']);
    expect(module.category, _promptTag['tagType']);
    expect(module.description, _promptTag['description']);
    expect(module.content, _promptTag['promptContent']);
    expect(module.enabled, isTrue);
    expect(card.promptModules.last.content, '整理资料时可参考原目录。');
    expect(card.promptModules.last.enabled, isFalse);
    expect(plan.cards.last.promptModules, isEmpty);
  });

  test('无效文件和其他备份类型会中止解析', () {
    for (final document in <String>[
      '{broken',
      '{"chats":[]}',
      '{"name":"设置"}',
    ]) {
      expect(
        () => OxOperitRoleImporter.parseDocuments(<String>[document]),
        throwsFormatException,
      );
    }
  });

  test('一次写入角色卡并在重开后保留本地编辑', () async {
    final dir = await Directory.systemTemp.createTemp('operit_roles_');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/state.json';
    final providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: path),
    );
    addTearDown(providers.dispose);
    final plan = OxOperitRoleImporter.parseDocuments(<String>[
      jsonEncode(<String, dynamic>{
        'version': 2,
        'characterCards': <Object?>[
          <String, dynamic>{
            ..._archiveCard,
            'attachedTagIds': <String>['sources'],
          },
        ],
        'promptTags': <Object?>[_promptTag],
        'conversationGroups': <Object?>[],
      }),
    ]);
    final id = plan.cards.single.id;

    final results = await Future.wait(<Future<({int added, int skipped})>>[
      providers.importOperitRoleCards(plan),
      providers.importOperitRoleCards(plan),
    ]);
    expect(results, <({int added, int skipped})>[
      (added: 1, skipped: 0),
      (added: 0, skipped: 1),
    ]);
    expect(
      await providers.saveAgent(
        providers.resolveAgent(id).copyWith(systemPrompt: '本地编辑内容。'),
      ),
      isTrue,
    );
    expect(
      await providers.saveAgentPromptModule(
        id,
        plan.cards.single.promptModules.single.copyWith(enabled: false),
      ),
      isTrue,
    );

    final restored = OxAppProviders(
      persistence: OxPersistenceService(filePath: path),
    )..restoreFromDisk();
    addTearDown(restored.dispose);
    expect(await restored.importOperitRoleCards(plan), (added: 0, skipped: 1));
    final card = restored.agents.singleWhere((a) => a.id == id);
    expect(card.systemPrompt, '本地编辑内容。');
    expect(card.promptModules.single.enabled, isFalse);
    expect(card.promptModules.single.description, _promptTag['description']);
    expect(card.harness, oxHarnessApiBackend);
    expect(card.providerId, isEmpty);
    expect(restored.currentAgentId, 'ox');
  });

  test('写盘失败后 Agent 列表保留原状', () async {
    final dir = await Directory.systemTemp.createTemp('operit_roles_failure_');
    addTearDown(() => dir.delete(recursive: true));
    final providers = OxAppProviders(
      persistence: _FailingPersistence('${dir.path}/state.json'),
    );
    addTearDown(providers.dispose);
    final plan = OxOperitRoleImporter.parseDocuments(<String>[
      _batchExport(<Object?>[_archiveCard]),
    ]);

    await expectLater(
      providers.importOperitRoleCards(plan),
      throwsA(isA<FileSystemException>()),
    );
    expect(providers.agents.any((a) => a.id == plan.cards.single.id), isFalse);
  });
}

class _FailingPersistence extends OxPersistenceService {
  _FailingPersistence(String path) : super(filePath: path);

  @override
  Future<void> saveConfirmed(
    Map<String, dynamic> state, {
    Set<String> deletedSlots = const <String>{},
  }) async {
    throw const FileSystemException('模拟写入失败');
  }
}
