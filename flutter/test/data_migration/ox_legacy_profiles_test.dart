import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_character_card.dart';
import 'package:orionekox/core/services/backup/ox_backup_avatars.dart';
import 'package:orionekox/core/services/migration/ox_legacy_profiles.dart';
import 'package:orionekox/core/services/providers/ox_provider_registry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Directory files;
  late String statePath;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('ox-profiles-test-');
    files = await Directory('${root.path}/files').create();
    statePath = '${root.path}/state.json';
  });

  tearDown(() => root.delete(recursive: true));

  Future<File> source(
    String id, [
    Map<String, Object?> values = const {},
  ]) async {
    final file = File('${files.path}/oxagents/$id/agent.json');
    await file.create(recursive: true);
    return file.writeAsString(jsonEncode({'id': id, 'name': id, ...values}));
  }

  Future<OxLegacyProfiles> plan({
    Map<String, dynamic> current = const {},
    Map<String, Object?> preferences = const {},
    Map<String, String> prior = const {},
    String? priorGlobal,
    Future<Map<String, String?>> Function(Map<String, String>)? unwrap,
  }) => oxPlanLegacyProfiles(
    files: files,
    current: current,
    preferences: preferences,
    statePath: statePath,
    priorAgentIds: prior,
    priorGlobalProviderId: priorGlobal,
    unwrapCredentials: unwrap ?? (_) async => {},
  );

  test(
    'recreates the exact legacy connection and keeps separate identities',
    () async {
      const endpoint = 'https://compat.example.test/api/';
      const prefs = {
        'ox.provider.id': 'anthropic',
        'ox.provider.base_url': endpoint,
        'ox.provider.api_key': 'fixture-global',
        'model_label': 'primary-model',
        'chat_temperature': '0.46',
        'reasoning_effort': 'high',
      };
      const currentProvider = OxProviderConfig(
        id: 'anthropic',
        name: 'anthropic',
        protocol: 'anthropic',
        endpoint: endpoint,
        apiKey: 'fixture-flutter',
        selectedModel: 'untouched-model',
        models: ['untouched-model'],
      );
      final current = {
        'activeProviderId': currentProvider.id,
        'userNickname': 'Current name',
        'providers': [currentProvider.toJson()],
        'agents': [
          const OxAgentSummary(id: 'ox', name: 'Current Agent').toJson(),
        ],
      };
      await source('ox', {
        'built_in': true,
        'pinned': true,
        'base_url': 'https://built-in.example.test/v1',
        'model': 'unused-built-in-model',
        'temperature': 0.7,
      });
      await source('independent-a', {
        'provider_id': 'anthropic',
        'base_url': endpoint,
        'api_key': 'fixture-a',
        'model': 'per-agent-model',
        'model_pool': ['secondary-model', 'per-agent-model', 'secondary-model'],
        'headers': [
          ['Authorization', 'Fixture overwritten'],
          ['authorization', 'Fixture custom authorization'],
          ['X-Mode', 'explicit'],
          ['X-Bad\nName', 'ignored'],
        ],
        'temperature': 0.81,
        'top_p': 0.42,
        'top_k': 12,
        'max_tokens': 4096,
        'reasoning_effort': 'medium',
        'frequency_penalty': 0.2,
        'extra_body': '{"service_option":true,"stream":false}',
        'tools_policy': {'example_tool': 'deny', 'another_tool': 'ask'},
      });
      await source('independent-b', {
        'provider_id': 'anthropic',
        'base_url': endpoint,
        'api_key': 'fixture-b',
        'model': 'per-agent-model',
        'archived': true,
      });
      await source('inherited-key', {
        'base_url': 'https://dedicated.example.test/v1',
        'model': 'dedicated-model',
      });
      await source('echo', {'built_in': true, 'emoji': '🔁'});

      final result = await plan(current: current, preferences: prefs);
      expect(result.changed, isTrue);
      expect(result.hasPending, isFalse);
      expect(result.state['activeProviderId'], currentProvider.id);
      expect(result.state['userNickname'], 'Current name');
      expect(
        (result.state['providers'] as List).first,
        currentProvider.toJson(),
      );
      expect(_agent(result, 'ox').id, isNot('ox'));
      expect(_agent(result, 'ox').builtIn, isTrue);
      expect(_agent(result, 'ox').pinned, isTrue);
      expect(_agent(result, 'ox').temperatureOverride, 0.7);
      expect(_agent(result, 'ox').providerId, result.globalProviderId);
      expect(_agent(result, 'ox').model, isEmpty);
      final inherited = _provider(result, result.globalProviderId!);
      expect(inherited.endpoint, endpoint);
      expect(inherited.selectedModel, 'primary-model');
      expect(inherited.protocol, 'openai');
      expect(inherited.apiKey, 'fixture-global');
      expect(inherited.temperature, 0.46);
      expect(inherited.reasoningEffort, 'high');
      expect(_agent(result, 'echo').providerId, oxLegacyOfflineProviderId);
      expect(_agent(result, 'echo').avatar, 'emoji:🔁');
      expect(_agent(result, 'independent-b').archived, isTrue);

      final alpha = _agent(result, 'independent-a');
      final beta = _agent(result, 'independent-b');
      expect(alpha.providerId, isNot(beta.providerId));
      expect(alpha.providerId, isNot(result.globalProviderId));
      expect(alpha.id, 'independent-a');
      expect(alpha.model, 'per-agent-model');
      expect(alpha.disabledTools, {'example_tool'});
      final provider = _provider(result, alpha.providerId);
      expect(provider.models, ['per-agent-model', 'secondary-model']);
      expect(provider.apiKey, 'fixture-a');
      expect(_provider(result, beta.providerId).apiKey, 'fixture-b');
      expect(provider.protocol, 'openai');
      final inheritedKey = _provider(
        result,
        _agent(result, 'inherited-key').providerId,
      );
      expect(inheritedKey.endpoint, 'https://dedicated.example.test/v1');
      expect(inheritedKey.apiKey, 'fixture-global');
      expect(inheritedKey.selectedModel, 'dedicated-model');
      final protocol = OxProviderRegistry.resolve(provider.protocol);
      expect(
        protocol.chatUrl(provider.endpoint),
        'https://compat.example.test/api/chat/completions',
      );
      expect(
        protocol.buildAuthHeaders(
          apiKey: provider.apiKey,
          authTypeOverride: provider.authType,
          customHeaders: provider.customHeaders,
        ),
        {'authorization': 'Fixture custom authorization', 'X-Mode': 'explicit'},
      );
      final body = protocol.buildRequestBody(
        model: alpha.model,
        messages: const [],
        options: provider.toRequestOptions(agent: alpha),
      );
      expect(body, containsPair('temperature', 0.81));
      expect(body, containsPair('top_p', 0.42));
      expect(body, containsPair('top_k', 12));
      expect(body, containsPair('max_tokens', 4096));
      expect(body, containsPair('reasoning_effort', 'medium'));
      expect(body, containsPair('frequency_penalty', 0.2));
      expect(body, containsPair('service_option', true));
      expect(body, containsPair('stream', true));
      expect(
        (await plan(current: current, preferences: prefs)).agentIds,
        result.agentIds,
      );
    },
  );

  test(
    'retries failed keys and preserves tombstones across later imports',
    () async {
      const preferences = {
        'ox.provider.base_url': 'https://global.example.test/v1',
        'ox.provider.api_key': 'ox1:fixture-global',
        'ox.provider.model': 'global-model',
      };
      await source('inherited');
      await source('waiting', {
        'base_url': 'https://specific.example.test/v1',
        'api_key': 'ox1:fixture-specific',
        'model': 'specific-model',
      });
      await source('ready', {
        'base_url': 'https://another.example.test/v1',
        'api_key': 'fixture-ready',
        'model': 'ready-model',
      });
      await source('bridge', {
        'harness': 'opencode',
        'harness_endpoint': 'bridge.example.test:8080',
        'harness_token': 'ox1:fixture-bridge',
        'harness_header_name': 'X-Test',
        'harness_auth_type': 'header',
        'harness_custom_headers': '{"X-Extra":"fixture-header"}',
        'harness_key_pool': 'fixture-pool',
        'harness_model': 'bridge-model',
        'harness_cwd': '/example/work',
        'harness_compact_command': 'compact {session}',
      });
      final requests = <Map<String, String>>[];
      final first = await plan(
        preferences: preferences,
        unwrap: (slots) async {
          requests.add(slots);
          return {for (final key in slots.keys) key: null};
        },
      );
      expect(first.globalProviderId, isNull);
      expect(first.hasPending, isTrue);
      expect(first.agentIds, {'ready': 'ready'});
      expect(requests, [
        {'global:apiKey': 'ox1:fixture-global'},
        {
          'bridge:harness_token': 'ox1:fixture-bridge',
          'waiting:api_key': 'ox1:fixture-specific',
        },
      ]);
      expect(jsonEncode(first.state), isNot(contains('ox1:')));

      Future<Map<String, String?>> recover(Map<String, String> slots) async => {
        for (final entry in slots.entries) entry.key: entry.value.substring(4),
      };
      final second = await plan(
        current: first.state,
        preferences: preferences,
        prior: first.agentIds,
        unwrap: recover,
      );
      expect(second.hasPending, isFalse);
      expect(
        second.agentIds.keys,
        unorderedEquals(['ready', 'bridge', 'inherited', 'waiting']),
      );
      expect(second.state['activeProviderId'], second.globalProviderId);
      expect(_agent(second, 'inherited').providerId, second.globalProviderId);
      expect(
        _provider(second, _agent(second, 'waiting').providerId).apiKey,
        'fixture-specific',
      );
      expect(_agent(second, 'bridge').providerId, oxLegacyOfflineProviderId);
      expect(_agent(second, 'bridge').harnessToken, 'fixture-bridge');
      expect(_agent(second, 'bridge').harness, 'opencode');
      expect(_agent(second, 'bridge').harnessHeaderName, 'X-Test');
      expect(
        _agent(second, 'bridge').harnessCustomHeaders,
        contains('fixture-header'),
      );
      expect(_agent(second, 'bridge').harnessKeyPool, 'fixture-pool');
      expect(_agent(second, 'bridge').harnessCwd, '/example/work');

      await source('late');
      final edited = {
        ...second.state,
        'agents': (second.state['agents'] as List)
            .where((agent) => agent['id'] != 'ready')
            .toList(),
        'providers': (second.state['providers'] as List)
            .where((provider) => provider['id'] != second.globalProviderId)
            .toList(),
      };
      final third = await plan(
        current: edited,
        preferences: preferences,
        prior: second.agentIds,
        priorGlobal: second.globalProviderId,
        unwrap: recover,
      );
      expect(third.hasPending, isFalse);
      expect(third.agentIds['ready'], 'ready');
      expect(
        (third.state['agents'] as List).any((value) => value['id'] == 'ready'),
        isFalse,
      );
      expect(third.state['providers'], edited['providers']);
      expect(_agent(third, 'late').providerId, second.globalProviderId);
      final repeat = await plan(
        current: third.state,
        preferences: preferences,
        prior: third.agentIds,
        priorGlobal: third.globalProviderId,
        unwrap: recover,
      );
      expect(repeat.changed, isFalse);
      expect(repeat.state, third.state);
    },
  );

  test(
    'imports prompt revisions, optional persona and managed avatar pixels',
    () async {
      final photo = await _testPhoto();
      final avatar = await File('${files.path}/oxavatars/persona.png')
          .create(recursive: true);
      await avatar.writeAsBytes(photo);
      final userAvatar = await File('${files.path}/oxavatar/avatar.png')
          .create(recursive: true);
      await userAvatar.writeAsBytes(photo);
      final profile = await source('persona', {
        'name': 'Persona',
        'agents_md': '# Stored prompt',
        'avatar_path': avatar.path,
        'first_mes': 'Hello from the fixture.',
        'remark': 'An optional note.',
        'persona': {
          'slots': {
            'mbti': {
              'enabled': ['ESFP', 'INTJ', 'unknown', 'ESFP'],
            },
            'style': {
              'enabled': ['warm'],
            },
          },
          'expression': {'sameAddressMax': 7},
          'intense': {'enabled': true, 'level': 2},
        },
      });
      final prompt = File('${profile.parent.path}/AGENTS.md');
      await prompt.writeAsString('# Updated prompt\n');
      await profile.setLastModified(DateTime.utc(2025));
      await prompt.setLastModified(DateTime.utc(2026));

      final fallback = await source('fallback', {
        'agents_md': 'Stored prompt wins',
        'emoji': '✨',
        'avatar_path': '${files.path}/oxavatars/fallback.png',
      });
      await Link('${files.path}/oxavatars/fallback.png').create(avatar.path);
      final stale = File('${fallback.parent.path}/AGENTS.md');
      await stale.writeAsString('Stale mirror');
      await stale.setLastModified(DateTime.utc(2025));
      await fallback.setLastModified(DateTime.utc(2026));
      await source('other-owner', {'avatar_path': avatar.path, 'emoji': '🧩'});

      final result = await plan(
        preferences: {'nickname': ' Sample ', 'avatar_path': userAvatar.path},
      );
      expect(result.hasPending, isFalse);
      expect(result.changed, isTrue);
      expect(result.state['userNickname'], 'Sample');
      final agent = _agent(result, 'persona');
      expect(agent.systemPrompt, '# Updated prompt\n');
      expect(agent.promptModules.map((module) => module.title), [
        'MBTI',
        '说话风格',
        '关系张力',
        '表达方式',
      ]);
      expect(agent.promptModules.first.content, '你的性格类型是 INTJ 建筑师、ESFP 表演者。');
      expect(agent.promptModules.last.content, contains('同一称呼 ≤ 7 次'));
      expect(OxCharacterCard.openingFor(agent), 'Hello from the fixture.');
      expect(agent.characterCardJson, contains('An optional note.'));
      expect(_agent(result, 'fallback').systemPrompt, 'Stored prompt wins');
      expect(_agent(result, 'fallback').avatar, 'emoji:✨');
      expect(_agent(result, 'other-owner').avatar, 'emoji:🧩');
      expect(agent.avatar, startsWith('image:$statePath.avatars/'));
      expect(
        OxBackupAvatars(statePath).readManagedAvatar(agent.avatar),
        isNotNull,
      );
      expect(
        OxBackupAvatars(statePath)
            .readManagedAvatar(result.state['userAvatar'] as String),
        isNotNull,
      );
      expect(await avatar.readAsBytes(), photo);
      expect(await prompt.readAsString(), '# Updated prompt\n');
      final retriedWrite = await plan();
      expect(_agent(retriedWrite, 'persona').avatar, agent.avatar);
    },
  );

  test(
    'malformed and oversized profiles leave existing state untouched',
    () async {
      final corrupt = await source('broken');
      await corrupt.writeAsString('malformed');
      await source('invalid-key', {'api_key': 17});
      await source('key-without-endpoint', {'api_key': 'fixture-partial'});
      await source('invalid-endpoint', {'base_url': 'file:///secret'});
      await source('different-owner', {'id': 'existing'});
      final oversized = await source('oversized');
      final handle = await oversized.open(mode: FileMode.append);
      await handle.truncate(1024 * 1024 + 1);
      await handle.close();
      final current = {
        'activeProviderId': 'existing',
        'providers': [
          const OxProviderConfig(
            id: 'existing',
            name: 'Existing',
            endpoint: 'https://current.example.test',
            selectedModel: 'existing-model',
            models: ['existing-model'],
          ).toJson(),
        ],
      };
      final result = await plan(current: current);
      expect(result.hasPending, isTrue);
      expect(result.changed, isFalse);
      expect(result.agentIds, isEmpty);
      expect(result.state, current);
    },
  );
}

OxAgentSummary _agent(OxLegacyProfiles result, String sourceId) {
  final agents = (result.state['agents'] as List).cast<Map<String, dynamic>>();
  return OxAgentSummary.fromJson(
    agents.firstWhere((agent) => agent['id'] == result.agentIds[sourceId]),
  );
}

OxProviderConfig _provider(OxLegacyProfiles result, String id) {
  final providers = (result.state['providers'] as List)
      .cast<Map<String, dynamic>>();
  return OxProviderConfig.fromJson(
    providers.firstWhere((value) => value['id'] == id),
  );
}

Future<Uint8List> _testPhoto() async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawPaint(ui.Paint()..color = const ui.Color(0xff5494d3));
  final picture = recorder.endRecording();
  final image = await picture.toImage(4, 4);
  try {
    return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
        .asUint8List();
  } finally {
    image.dispose();
    picture.dispose();
  }
}
