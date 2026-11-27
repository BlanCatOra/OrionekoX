import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_prompt_profiles.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';

void main() {
  final root = Directory('test/fixtures/prompt_profiles');
  String file(String name) =>
      File('${root.path}/$name.json').readAsStringSync();
  test('旧 Java 独立导出的配置和规则可逐字段导入、再导出，重导不重复', () {
    final raw = file('catalog-v3'), rules = file('catalog-rules');
    var lib = const OxPromptProfiles().importText(raw);
    expect(lib.enabled, isFalse);
    expect(lib.profiles.single.toJson(), jsonDecode(raw));
    expect(lib.rules, isEmpty);
    lib = lib.importText(rules).importText(rules);
    expect(lib.rules.map((r) => r.toJson()).toList(), jsonDecode(rules));
    expect(lib.importText(raw).toJson(), lib.toJson());
    const otherSource = (
      provider: 'local',
      model: 'catalog-A',
      reasoning: 'xhigh',
      source: 'tool',
    );
    expect(lib.change(enabled: true).select(otherSource), isNull);
    final userFallback = lib
        .setFallback('catalog')
        .importText(raw)
        .change(enabled: true);
    expect(userFallback.select(otherSource)?.level, 'global_default');
    final withChoices = lib.change(enabled: true, includeRecall: true);
    final imported = const OxPromptProfiles().importText(
      jsonEncode(withChoices.toJson()),
    );
    expect(imported.enabled, isFalse);
    expect(imported.includeRecall, isFalse);
    expect(
      withChoices.remove('catalog').toJson(),
      const OxPromptProfiles().toJson(),
    );
    expect(
      () => lib.importText(
        '{"id":"other","name":"test","blocks":[{"key":"system","enabled":"true"}]}',
      ),
      throwsFormatException,
    );
    final newer = jsonDecode(raw) as Map<String, dynamic>;
    newer['name'] = '目录修订';
    expect(() => lib.importText(jsonEncode(newer)), throwsFormatException);
    newer['version'] = 4;
    final next = lib.importText(jsonEncode(newer));
    expect(next.profiles.single.name, '目录修订');
    expect(next.rules.single.priority, 7);
    expect(
      () => const OxPromptProfiles().importText(rules),
      throwsFormatException,
    );
    expect(
      () => lib.importText('{"format_version":99,"profiles":[]}'),
      throwsFormatException,
    );
    expect(
      () =>
          lib.importText('{"id":"a","name":"a","blocks":[{"key":"unknown"}]}'),
      throwsFormatException,
    );
  });
  test('四维、优先级、服务商和全局回退，未命中的来源保持原配置', () {
    OxPromptProfile p(String id) => OxPromptProfile(id: id, name: id);
    const spec = OxProfileRule(
      profileId: 'exact',
      provider: 'local',
      model: 'Catalog.*-v?',
      reasoning: 'xhigh',
      source: 'chat',
      priority: 2,
    );
    final lib = OxPromptProfiles(
      enabled: true,
      profiles: [
        for (final id in ['exact', 'later', 'same', 'provider', 'global'])
          p(id),
      ],
      rules: const [
        OxProfileRule(profileId: 'global'),
        OxProfileRule(
          profileId: 'provider',
          provider: 'local',
          providerDefault: true,
        ),
        OxProfileRule(
          profileId: 'later',
          provider: 'local',
          model: 'Catalog.*-v?',
          reasoning: 'xhigh',
          source: 'chat',
          priority: 3,
        ),
        spec,
        OxProfileRule(
          profileId: 'same',
          provider: 'local',
          model: 'Catalog.*-v?',
          reasoning: 'xhigh',
          source: 'chat',
          priority: 2,
        ),
      ],
    );
    String? select(
      String provider,
      String model,
      String reasoning,
      String source,
    ) => lib
        .select((
          provider: provider,
          model: model,
          reasoning: reasoning,
          source: source,
        ))
        ?.profile
        .id;
    expect(select('LOCAL', 'catalog.one-v?', 'XHIGH', 'CHAT'), 'exact');
    expect(
      lib.selectRule((
        provider: 'LOCAL',
        model: 'catalog.one-v?',
        reasoning: 'XHIGH',
        source: 'CHAT',
      ))?.rule,
      same(spec),
    );
    expect(select('local', 'catalogXone-v?', 'xhigh', 'chat'), 'provider');
    expect(select('local', 'catalog.one-v?', 'high', 'chat'), 'provider');
    expect(select('local', 'catalog.one-v?', 'xhigh', 'tool'), 'provider');
    expect(select('other', 'catalog.one-v?', 'xhigh', 'chat'), 'global');
    final noFallback = lib.change(rules: [spec]);
    expect(
      noFallback.select((
        provider: 'other',
        model: 'catalog.one-v?',
        reasoning: 'xhigh',
        source: 'chat',
      )),
      isNull,
    );
    expect(
      lib.change(enabled: false).select((
        provider: 'local',
        model: 'catalog.one-v?',
        reasoning: 'xhigh',
        source: 'chat',
      )),
      isNull,
    );
  });
  test('确认保存后重启与指定 Agent 备份保持配置，过期编辑器不会覆盖', () async {
    final dir = Directory.systemTemp.createTempSync('profile_store_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final storage = OxPersistenceService(filePath: '${dir.path}/state.json');
    final app = OxAppProviders(persistence: storage);
    addTearDown(app.dispose);
    for (final id in ['reader', 'other']) {
      app.upsertAgent(OxAgentSummary(id: id, name: id));
    }
    final old = app.resolveAgent('reader').promptProfiles;
    final saved = old.importText(file('catalog-v3')).change(enabled: true);
    expect(await app.savePromptProfiles('reader', old, saved), isTrue);
    expect(
      await app.savePromptProfiles('reader', old, const OxPromptProfiles()),
      isFalse,
    );
    final other = const OxPromptProfiles().importText(
      '{"id":"private-other","name":"other","blocks":[]}',
    );
    expect(
      await app.savePromptProfiles('other', const OxPromptProfiles(), other),
      isTrue,
    );
    final reopened = OxAppProviders(persistence: storage)..restoreFromDisk();
    addTearDown(reopened.dispose);
    expect(
      reopened.resolveAgent('reader').promptProfiles.toJson(),
      saved.toJson(),
    );
    final backup = reopened.backupService.exportJson(
      OxBackupScope.selectedAgent,
      agentId: 'reader',
    );
    expect(backup, isNot(contains('private-other')));
    final dest = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/fresh.json'),
    );
    addTearDown(dest.dispose);
    await dest.importBackupJson(backup);
    expect(dest.resolveAgent('reader').promptProfiles.toJson(), saved.toJson());
    final future = {'format_version': 2, 'notes': '保留未知版本'};
    expect(
      OxAgentSummary.fromJson({
        'id': 'a',
        'name': 'a',
        'promptProfiles': future,
      }).toJson()['promptProfiles'],
      future,
    );
  });
}
