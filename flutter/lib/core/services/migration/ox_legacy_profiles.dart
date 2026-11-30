import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';
import 'package:orionekox/core/services/ox_avatar_photo.dart';

import 'ox_legacy_conversations.dart' show oxLegacyArchiveRelativePath;

class OxLegacyProfiles {
  const OxLegacyProfiles({
    required this.state,
    required this.agentIds,
    required this.globalProviderId,
    required this.hasPending,
    required this.changed,
    this.unavailableCredentials = 0,
    this.alternatePrompts = const {},
  });

  final Map<String, dynamic> state;

  /// 已提交的来源映射持续保留，包含用户后来删除的 Agent。
  final Map<String, String> agentIds;
  final String? globalProviderId;
  final bool hasPending;
  final bool changed;
  final int unavailableCredentials;
  final Map<String, String> alternatePrompts;
}

const _maxProfileBytes = 1024 * 1024;
const _maxAvatarBytes = 8 * 1024 * 1024;
const _maxCredentialLength = 64 * 1024;
const _secretBatchSize = 32;
const _globalKey = 'global:apiKey';
const _agentIdPrefix = 'legacy-android-agent-';
final _safeAgentId = RegExp(r'^[A-Za-z0-9_-][A-Za-z0-9._-]{0,127}$');

typedef _Unwrap = Future<Map<String, String?>> Function(Map<String, String>);
typedef _Source = ({String id, Map<String, dynamic> json, String prompt});

/// 读取 Java 持久资料并追加到 Flutter 状态。调用方统一提交状态与迁移回执。
Future<OxLegacyProfiles> oxPlanLegacyProfiles({
  required Directory files,
  required Map<String, dynamic> current,
  required Map<String, Object?> preferences,
  required String statePath,
  required Map<String, String> priorAgentIds,
  required Future<Map<String, String?>> Function(Map<String, String>)
  unwrapCredentials,
  String? priorGlobalProviderId,
  String? archiveFingerprint,
}) async {
  final portable = archiveFingerprint != null;
  String identity(String source) =>
      _digest(portable ? '$archiveFingerprint\u0000$source' : source);
  final state = Map<String, dynamic>.of(current);
  final agents = List<dynamic>.of(_list(current['agents']));
  final providers = List<dynamic>.of(_list(current['providers']));
  final agentIds = Map<String, String>.of(priorAgentIds);
  final usedAgents = {..._ids(agents), ...agentIds.values};
  final usedProviders = {
    ..._ids(providers),
    oxLegacyOfflineProviderId,
    ?priorGlobalProviderId,
  };

  final global = _GlobalConfig(preferences);
  var globalProviderId = priorGlobalProviderId;
  var pending = false;
  var changed = false;
  var unavailableCredentials = 0;
  final alternatePrompts = <String, String>{};
  var globalKey = global.rawKey;
  if (globalKey != null && globalKey.startsWith(oxVaultPrefix)) {
    final unlocked = await _unwrap({_globalKey: globalKey}, unwrapCredentials);
    globalKey = _unwrapped(globalKey, unlocked[_globalKey]);
  }
  if (portable && global.rawKey != null && globalKey == null) {
    globalKey = '';
    unavailableCredentials++;
  }
  if (globalProviderId == null && global.hasConnection) {
    final endpoint = global.endpoint;
    final model = global.model;
    if (endpoint == null ||
        endpoint.isEmpty ||
        model == null ||
        (!portable && model.isEmpty) ||
        globalKey == null ||
        !_canAppend(current['providers'])) {
      pending = true;
    } else {
      final id = _allocateId(
        portable
            ? '$oxLegacyProviderPrefix${identity('global')}'
            : '${oxLegacyProviderPrefix}global',
        usedProviders,
      );
      providers.add(
        _legacyProvider(
          id: id,
          name: global.preset,
          endpoint: endpoint,
          key: globalKey,
          model: model,
          models: [model],
          global: global,
        ).toJson(),
      );
      globalProviderId = id;
      if (!current.containsKey('activeProviderId')) {
        state['activeProviderId'] = id;
      }
    }
  }

  if (!current.containsKey('userNickname')) {
    final nickname = _text(preferences['nickname']).trim();
    if (nickname.isNotEmpty) {
      state['userNickname'] = nickname;
      changed = true;
    }
  }
  if (!current.containsKey('userAvatar')) {
    try {
      final avatar = await _managedAvatar(
        files,
        statePath,
        _text(preferences['avatar_path']),
        fromArchive: portable,
      );
      if (avatar != null) {
        state['userAvatar'] = avatar;
        changed = true;
      }
    } on FileSystemException {
      pending = true;
    }
  }

  Future<void> importBatch(List<_Source> sources) async {
    final ciphertexts = <String, String>{};
    for (final source in sources) {
      for (final key in ['api_key', 'harness_token']) {
        final value = _configCredential(source.json, key);
        if (value != null && value.startsWith(oxVaultPrefix)) {
          ciphertexts['${source.id}:$key'] = value;
        }
      }
    }
    final unlocked = await _unwrap(ciphertexts, unwrapCredentials);
    for (final source in sources) {
      try {
        final json = source.json;
        final rawKey = _configCredential(json, 'api_key');
        final rawToken = _configCredential(json, 'harness_token');
        var key = _unwrapped(rawKey, unlocked['${source.id}:api_key']);
        var token = _unwrapped(
          rawToken,
          unlocked['${source.id}:harness_token'],
        );
        if (portable &&
            key == null &&
            rawKey?.startsWith(oxVaultPrefix) == true) {
          unavailableCredentials++;
          key = '';
        }
        if (portable &&
            token == null &&
            rawToken?.startsWith(oxVaultPrefix) == true) {
          unavailableCredentials++;
          token = '';
        }
        if (key == null || token == null) throw const FormatException();
        final harness = _configString(json, 'harness');
        if (harness == null) throw const FormatException();
        final builtIn = _flag(json['built_in']);
        final name = _text(json['name']);
        var providerId = oxLegacyOfflineProviderId;
        var model = _text(json['model']).trim();
        OxProviderConfig? provider;
        if (harness.isEmpty || harness == oxHarnessApiBackend) {
          final target = _apiTarget(
            source,
            global,
            dedicatedKey: key,
            globalKey: globalKey,
            builtIn: builtIn,
            allowUnselectedModel: portable,
          );
          model = target.model;
          if (target.endpoint.isNotEmpty) {
            if (target.inherits && globalProviderId != null) {
              providerId = globalProviderId;
              model = '';
            } else {
              if (!_canAppend(current['providers'])) {
                throw const FormatException();
              }
              providerId = _allocateId(
                '$oxLegacyProviderPrefix${identity(source.id)}',
                usedProviders,
              );
              provider = _legacyProvider(
                id: providerId,
                name: name,
                endpoint: target.endpoint,
                key: target.key,
                model: model,
                models: target.models,
                global: global,
                json: json,
                headers: target.headers,
              );
            }
          }
        }

        final avatar = await _managedAvatar(
          files,
          statePath,
          _text(json['avatar_path']),
          sourceId: source.id,
          fromArchive: portable,
        );
        final id = _allocateId(
          '$_agentIdPrefix${identity(source.id)}',
          usedAgents,
          preferred: portable ? null : source.id,
        );
        final agent = _legacyAgent(
          json,
          id: id,
          name: name,
          prompt: source.prompt,
          avatar: avatar,
          providerId: providerId,
          model: model,
          builtIn: !portable && builtIn,
          harness: harness,
          token: token,
          portable: portable,
        );
        if (provider != null) providers.add(provider.toJson());
        agents.add(agent.toJson());
        final embeddedPrompt = _text(json['agents_md']);
        if (portable &&
            embeddedPrompt.trim().isNotEmpty &&
            embeddedPrompt != source.prompt) {
          alternatePrompts[id] = embeddedPrompt;
        }
        agentIds[source.id] = id;
      } on FormatException {
        pending = true;
      } on FileSystemException {
        pending = true;
      }
    }
  }

  final profiles = Directory.fromUri(files.absolute.uri.resolve('oxagents/'));
  try {
    final type = await FileSystemEntity.type(profiles.path, followLinks: false);
    if (type == FileSystemEntityType.directory) {
      final folders = await profiles.list(followLinks: false).toList();
      folders.sort((a, b) => a.path.compareTo(b.path));
      final batch = <_Source>[];
      for (final folder in folders.whereType<Directory>()) {
        final id = folder.uri.pathSegments.where((s) => s.isNotEmpty).last;
        if (agentIds.containsKey(id) || !_safeAgentId.hasMatch(id)) continue;
        try {
          final source = await _readSource(folder, id, fromArchive: portable);
          if (source == null) continue;
          if (!_canAppend(current['agents'])) throw const FormatException();
          batch.add(source);
          if (batch.length == _secretBatchSize) {
            await importBatch(batch);
            batch.clear();
          }
        } on FormatException {
          pending = true;
        } on FileSystemException {
          pending = true;
        }
      }
      if (batch.isNotEmpty) await importBatch(batch);
    } else if (type != FileSystemEntityType.notFound) {
      pending = true;
    }
  } on FileSystemException {
    pending = true;
  }

  if (providers.length != _list(current['providers']).length) {
    state['providers'] = providers;
    changed = true;
  }
  if (agents.length != _list(current['agents']).length) {
    state['agents'] = agents;
    changed = true;
  }
  return OxLegacyProfiles(
    state: state,
    agentIds: agentIds,
    globalProviderId: globalProviderId,
    hasPending: pending,
    changed: changed,
    unavailableCredentials: unavailableCredentials,
    alternatePrompts: alternatePrompts,
  );
}

/// 将独立归档映射为本机的 Agent 和专属 Provider。
({OxAgentSummary agent, OxProviderConfig? provider})
oxProjectLegacyAgentArchive(Map<String, dynamic> json, {required String id}) {
  final name = _text(json['name']).trim();
  if (name.isEmpty) throw const FormatException('归档中缺少 Agent 名称。');
  final prompt = _text(json['agents_md']);
  final harness = _text(json['harness']).trim();
  var model = _text(json['model']).trim();
  OxProviderConfig? provider;
  if (harness.isEmpty || harness == oxHarnessApiBackend) {
    final global = _GlobalConfig(const {});
    final target = _apiTarget(
      (id: id, json: json, prompt: prompt),
      global,
      dedicatedKey: '',
      globalKey: '',
      builtIn: false,
      allowUnselectedModel: true,
    );
    model = target.model;
    if (target.endpoint.isNotEmpty) {
      provider = _legacyProvider(
        id: '$id-provider',
        name: name,
        endpoint: target.endpoint,
        key: '',
        model: model,
        models: target.models,
        global: global,
        json: json,
        headers: target.headers,
      );
    }
  }
  return (
    agent: _legacyAgent(
      json,
      id: id,
      name: name,
      prompt: prompt,
      avatar: null,
      providerId: provider?.id ?? oxLegacyOfflineProviderId,
      model: model,
      builtIn: false,
      harness: harness,
      token: '',
      portable: true,
    ),
    provider: provider,
  );
}

Future<String> oxNormalizeLegacyArchiveAvatar(Uint8List bytes) async {
  final png = await _avatarPng(bytes);
  if (png == null) throw const FormatException('无法读取归档中的头像。');
  return 'data:image/png;base64,${base64Encode(png)}';
}

OxAgentSummary _legacyAgent(
  Map<String, dynamic> json, {
  required String id,
  required String name,
  required String prompt,
  required String? avatar,
  required String providerId,
  required String model,
  required bool builtIn,
  required String harness,
  required String token,
  bool portable = false,
}) {
  final temperature = _number(json['temperature']);
  final topP = _number(json['top_p']);
  final topK = _int(json['top_k']);
  final emoji = _text(json['emoji'], '🤖').trim();
  return OxAgentSummary(
    id: id,
    name: name,
    avatar: avatar ?? (emoji.isEmpty ? '' : 'emoji:$emoji'),
    providerId: providerId,
    model: model,
    systemPrompt: prompt,
    characterCardJson: _cardMetadata(json),
    promptModules: _personaModules(json['persona']),
    disabledTools: {
      for (final entry in _map(json['tools_policy']).entries)
        if (entry.value == 'deny') entry.key,
    },
    pinned: _flag(json['pinned']),
    builtIn: builtIn,
    archived: _flag(json['archived']),
    harness: harness.isEmpty ? oxHarnessApiBackend : harness,
    harnessEndpoint: _text(json['harness_endpoint']).trim(),
    harnessToken: token,
    harnessAuthType: _text(json['harness_auth_type'], 'bearer'),
    harnessHeaderName: _text(json['harness_header_name']),
    harnessCustomHeaders: _text(json['harness_custom_headers']),
    harnessKeyPool: _text(json['harness_key_pool']),
    harnessTransport: _text(json['harness_transport']),
    harnessCwd: portable ? '' : _text(json['harness_cwd']),
    harnessModel: _text(json['harness_model']),
    harnessAgent: _text(json['harness_agent']),
    harnessCompactCommand: portable
        ? ''
        : _text(json['harness_compact_command']),
    temperature: temperature != null && temperature >= 0 && temperature <= 2
        ? temperature
        : null,
    maxTokens: _int(json['max_tokens']),
    topPOverride: topP != null && topP >= 0 && topP <= 1 ? topP : null,
    topKOverride: topK > 0 ? topK : null,
  );
}

class _GlobalConfig {
  _GlobalConfig(Map<String, Object?> prefs)
    : preset = _text(prefs['ox.provider.id'], 'deepseek').trim(),
      endpoint = _endpoint(_configString(prefs, 'ox.provider.base_url')),
      rawKey = _configCredential(prefs, 'ox.provider.api_key'),
      model = _globalModel(prefs),
      temperature = _number(prefs['chat_temperature']) ?? 0.7,
      effort = _globalEffort(_text(prefs['reasoning_effort']));

  final String preset;
  final String? endpoint;
  final String? rawKey;
  final String? model;
  final double temperature;
  final String effort;

  bool get hasConnection => endpoint != '' || rawKey != '' || model == null;

  static String? _globalModel(Map<String, Object?> prefs) {
    final model = _configString(prefs, 'ox.provider.model');
    if (model != '') return model;
    final label = _configString(prefs, 'model_label');
    return label == '默认' ? '' : label;
  }

  static String _globalEffort(String value) =>
      const {'low', 'medium', 'high', 'xhigh', 'max'}.contains(value)
      ? value
      : 'auto';
}

typedef _ApiTarget = ({
  String endpoint,
  String key,
  String model,
  List<String> models,
  Map<String, String> headers,
  bool inherits,
});

_ApiTarget _apiTarget(
  _Source source,
  _GlobalConfig global, {
  required String dedicatedKey,
  required String? globalKey,
  required bool builtIn,
  bool allowUnselectedModel = false,
}) {
  final json = source.json;
  final ownEndpoint = _endpoint(_configString(json, 'base_url'));
  final ownModel = _configString(json, 'model');
  if (ownEndpoint == null || ownModel == null) throw const FormatException();
  final dedicated =
      dedicatedKey.isNotEmpty || (!builtIn && ownEndpoint.isNotEmpty);
  final echo = source.id == 'echo' && dedicatedKey.isEmpty;
  final globalEndpoint = global.endpoint;
  final String? endpoint;
  if (echo || (dedicated && ownEndpoint.isNotEmpty)) {
    endpoint = ownEndpoint;
  } else {
    endpoint = globalEndpoint == '' ? ownEndpoint : globalEndpoint;
  }
  final key = dedicatedKey.isNotEmpty || echo ? dedicatedKey : globalKey;
  final globalModel = global.model;
  var model = dedicated && ownModel.isNotEmpty
      ? ownModel
      : (globalModel == '' ? ownModel : globalModel);
  if (echo && endpoint == '') model ??= ownModel;
  if (endpoint == null ||
      key == null ||
      model == null ||
      (endpoint.isEmpty && key.isNotEmpty)) {
    throw const FormatException();
  }
  final extraBody = _text(json['extra_body']);
  if (endpoint.isNotEmpty && model.isEmpty) {
    model = _extraModel(extraBody);
    if (model.isEmpty && !allowUnselectedModel) throw const FormatException();
  }
  final models = [
    for (final value in {
      model,
      ..._list(json['model_pool']).whereType<String>().map((s) => s.trim()),
    })
      if (value.isNotEmpty) value,
  ];
  final headers = _legacyHeaders(json['headers']);
  final topP = _number(json['top_p']) ?? 1;
  final temperature = _number(json['temperature']);
  final effort = _agentEffort(json);
  final inherits =
      !dedicated &&
      !echo &&
      endpoint == globalEndpoint &&
      model == globalModel &&
      models.length == 1 &&
      headers.isEmpty &&
      topP == 1 &&
      (temperature == null || (temperature >= 0 && temperature <= 2)) &&
      _int(json['top_k']) <= 0 &&
      _int(json['reasoning_budget']) <= 0 &&
      (effort == 'auto' || effort == global.effort) &&
      (_number(json['presence_penalty']) ?? 0) == 0 &&
      (_number(json['frequency_penalty']) ?? 0) == 0 &&
      _int(json['seed'], -1) < 0 &&
      _text(json['stop']).trim().isEmpty &&
      _toolChoice(json) == 'auto' &&
      _flag(json['parallel_tool_calls'], true) &&
      extraBody.trim().isEmpty &&
      _text(json['enabled_efforts']).trim().isEmpty;

  return (
    endpoint: endpoint,
    key: key,
    model: model,
    models: models,
    headers: headers,
    inherits: inherits,
  );
}

OxProviderConfig _legacyProvider({
  required String id,
  required String name,
  required String endpoint,
  required String key,
  required String model,
  required List<String> models,
  required _GlobalConfig global,
  Map<String, dynamic> json = const {},
  Map<String, String> headers = const {},
}) {
  final topP = _number(json['top_p']) ?? 1.0;
  final temperature = _number(json['temperature']) ?? global.temperature;
  final effort = _agentEffort(json);
  final levels = _text(json['enabled_efforts'])
      .split(',')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toSet()
      .toList();
  final capabilities = OxModelCapabilities.inferForModel(model);
  return OxProviderConfig(
    id: id,
    name: name.isEmpty ? '已迁移的服务商' : name,
    endpoint: endpoint,
    models: models,
    selectedModel: model,
    protocol: 'openai',
    apiKey: key,
    authType: headers.keys.any((name) => name.toLowerCase() == 'authorization')
        ? 'custom'
        : 'bearer',
    customHeaders: headers,
    isCustom: true,
    userAdded: true,
    supportsTools: capabilities.supportsTools,
    supportsVision: capabilities.supportsVision,
    supportsThinking: capabilities.supportsThinking || levels.isNotEmpty,
    supportsLongContext: capabilities.supportsLongContext,
    modelCapabilities: {
      if (levels.isNotEmpty)
        model: capabilities.copyWith(
          supportsThinking: true,
          supportedThinkingLevels: levels,
        ),
    },
    reasoningEffort: effort == 'auto' ? global.effort : effort,
    reasoningBudget: _int(json['reasoning_budget']),
    temperature: temperature >= 0 ? temperature : null,
    topP: topP >= 0 ? topP : null,
    topK: _int(json['top_k']),
    presencePenalty: _number(json['presence_penalty']) ?? 0,
    frequencyPenalty: _number(json['frequency_penalty']) ?? 0,
    seed: _int(json['seed'], -1),
    stop: _text(json['stop']),
    toolChoice: _toolChoice(json),
    parallelToolCalls: _flag(json['parallel_tool_calls'], true),
    extraBody: _text(json['extra_body']),
    timeoutSec: 120,
  );
}

String _agentEffort(Map<String, dynamic> json) {
  final value = _text(json['reasoning_effort']).trim();
  return value.isEmpty ? 'auto' : value;
}

String _toolChoice(Map<String, dynamic> json) {
  final value = _text(json['tool_choice']).trim();
  return value.isEmpty ? 'auto' : value;
}

String _extraModel(String extra) {
  if (extra.trim().isEmpty) return '';
  try {
    return _text(_map(jsonDecode(extra))['model']).trim();
  } on FormatException {
    return '';
  }
}

String? _endpoint(String? value) {
  if (value == null || value.isEmpty) return value;
  final uri = Uri.tryParse(value);
  if (uri == null ||
      (uri.scheme != 'https' && uri.scheme != 'http') ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    return null;
  }
  // Java 总在地址末尾追加 /chat/completions。
  final base = value.replaceFirst(RegExp(r'/+$'), '');
  return base.endsWith('/chat/completions') ? '$base/chat/completions' : value;
}

final _headerName = RegExp(r"^[!#$%&'*+.^_`|~0-9A-Za-z-]+$");
Map<String, String> _legacyHeaders(Object? raw) {
  final entries = <String, MapEntry<String, String>>{};
  for (final pair in _list(raw).whereType<List>()) {
    if (pair.length < 2) continue;
    final name = _text(pair[0]).trim();
    final value = _text(pair[1]);
    if (!_headerName.hasMatch(name) || value.contains(RegExp(r'[\r\n]'))) {
      continue;
    }
    entries[name.toLowerCase()] = MapEntry(name, value);
  }
  return Map.fromEntries(entries.values);
}

Future<_Source?> _readSource(
  Directory folder,
  String id, {
  required bool fromArchive,
}) async {
  final file = File.fromUri(folder.uri.resolve('agent.json'));
  final type = await FileSystemEntity.type(file.path, followLinks: false);
  if (type == FileSystemEntityType.notFound) return null;
  if (type != FileSystemEntityType.file) throw const FormatException();
  final bytes = await _readBounded(file, _maxProfileBytes);
  final decoded = jsonDecode(utf8.decode(bytes));
  if (decoded is! Map<String, dynamic> ||
      decoded['id'] != id ||
      _text(decoded['name']).trim().isEmpty) {
    throw const FormatException();
  }
  var prompt = _text(decoded['agents_md']);
  final mirror = File.fromUri(folder.uri.resolve('AGENTS.md'));
  if (await FileSystemEntity.type(mirror.path, followLinks: false) ==
          FileSystemEntityType.file &&
      (fromArchive ||
          (await mirror.lastModified()).isAfter(await file.lastModified()))) {
    final text = utf8.decode(await _readBounded(mirror, _maxProfileBytes));
    if (text.trim().isNotEmpty) prompt = text;
  }
  return (id: id, json: decoded, prompt: prompt);
}

Future<Uint8List> _readBounded(File file, int limit) async {
  final input = await file.open();
  try {
    final length = await input.length();
    if (length > limit) throw const FormatException();
    final bytes = await input.read(length + 1);
    if (bytes.length != length) throw const FormatException();
    return bytes;
  } finally {
    await input.close();
  }
}

Future<Map<String, String?>> _unwrap(
  Map<String, String> slots,
  _Unwrap unwrapCredentials,
) async {
  if (slots.isEmpty) return const {};
  try {
    return await unwrapCredentials(slots);
  } on Exception {
    return const {};
  }
}

String? _unwrapped(String? raw, String? plain) {
  if (raw == null || !raw.startsWith(oxVaultPrefix)) return raw;
  final text = plain?.trim();
  return text == null ||
          text.isEmpty ||
          text.startsWith(oxVaultPrefix) ||
          !_validCredential(text)
      ? null
      : text;
}

String? _configString(Map<String, Object?> values, String key) {
  if (!values.containsKey(key)) return '';
  final value = values[key];
  return value is String ? value.trim() : null;
}

String? _configCredential(Map<String, Object?> values, String key) {
  final credential = _configString(values, key);
  return credential != null && _validCredential(credential) ? credential : null;
}

bool _validCredential(String credential) =>
    credential.length <= _maxCredentialLength &&
    !credential.contains(RegExp(r'[\r\n\x00]'));

String _text(Object? value, [String fallback = '']) =>
    value is String ? value : fallback;
List<dynamic> _list(Object? value) => value is List ? value : const [];
Map<String, dynamic> _map(Object? value) =>
    value is Map<String, dynamic> ? value : const {};
double? _number(Object? value) {
  final number = value is num
      ? value.toDouble()
      : double.tryParse(_text(value));
  return number != null && number.isFinite ? number : null;
}

int _int(Object? value, [int fallback = 0]) =>
    _number(value)?.toInt() ?? fallback;
bool _flag(Object? value, [bool fallback = false]) => switch (value) {
  bool v => v,
  String v when v.toLowerCase() == 'true' => true,
  String v when v.toLowerCase() == 'false' => false,
  _ => fallback,
};

bool _canAppend(Object? value) => value == null || value is List;
Iterable<String> _ids(List<dynamic> values) =>
    values.whereType<Map>().map((value) => value['id']).whereType<String>();

String _allocateId(String base, Set<String> used, {String? preferred}) {
  if (preferred != null && used.add(preferred)) return preferred;
  var id = base;
  for (var suffix = 2; !used.add(id); suffix++) {
    id = '$base-$suffix';
  }
  return id;
}

String _digest(String value) =>
    sha256.convert(utf8.encode(value)).toString().substring(0, 32);

Future<String?> _managedAvatar(
  Directory files,
  String statePath,
  String raw, {
  String? sourceId,
  bool fromArchive = false,
}) async {
  final path = raw.trim();
  if (path.isEmpty) return null;
  final root = files.absolute.uri.normalizePath();
  final extension = RegExp(r'\.([a-z0-9]{1,5})$').firstMatch(path)?.group(1);
  final relativePaths = sourceId == null
      ? const ['oxavatar/avatar.jpg', 'oxavatar/avatar.png']
      : [
          'oxavatar/agent-$sourceId.png',
          'oxavatars/${_legacyAvatarName(sourceId)}.png',
          if (extension != null) 'oxagents/$sourceId/avatar.$extension',
        ];
  for (final relative in relativePaths) {
    final file = File.fromUri(root.resolve(relative));
    if (path != file.path &&
        path != _androidFilesAlias(file.path) &&
        (!fromArchive || oxLegacyArchiveRelativePath(path) != relative)) {
      continue;
    }
    var parentsAreSafe = true;
    var parent = file.parent;
    while (parent.uri != root) {
      if (await FileSystemEntity.type(parent.path, followLinks: false) !=
          FileSystemEntityType.directory) {
        parentsAreSafe = false;
        break;
      }
      parent = parent.parent;
    }
    if (!parentsAreSafe ||
        await FileSystemEntity.type(file.path, followLinks: false) !=
            FileSystemEntityType.file) {
      return null;
    }
    final Uint8List? png;
    try {
      png = await _avatarPng(await _readBounded(file, _maxAvatarBytes));
    } on FormatException {
      return null;
    }
    if (png == null) return null;
    return _writeManagedAvatar(statePath, png);
  }
  return null;
}

String _legacyAvatarName(String id) {
  final name = id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
  return name.length > 64 ? name.substring(0, 64) : name;
}

String _androidFilesAlias(String path) {
  if (path.startsWith('/data/data/')) {
    return path.replaceFirst('/data/data/', '/data/user/0/');
  }
  if (path.startsWith('/data/user/0/')) {
    return path.replaceFirst('/data/user/0/', '/data/data/');
  }
  return path;
}

Future<Uint8List?> _avatarPng(Uint8List bytes) async {
  if (bytes.isEmpty) return null;
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try {
        final w = descriptor.width;
        final h = descriptor.height;
        if (w <= 0 ||
            h <= 0 ||
            w > OxAvatarPhoto.maxDecodeSide ||
            h > OxAvatarPhoto.maxDecodeSide ||
            w * h > OxAvatarPhoto.maxDecodePixels) {
          return null;
        }
        final codec = await descriptor.instantiateCodec();
        try {
          final image = (await codec.getNextFrame()).image;
          try {
            final size = ui.Size(w.toDouble(), h.toDouble());
            final crop = OxAvatarPhoto.cropRect(
              size,
              size.center(ui.Offset.zero),
              1,
            );
            return await OxAvatarPhoto.render(image, crop);
          } finally {
            image.dispose();
          }
        } finally {
          codec.dispose();
        }
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
  } on Exception {
    return null;
  }
}

Future<String> _writeManagedAvatar(String statePath, Uint8List png) async {
  final root = Directory('$statePath.avatars').absolute;
  final type = await FileSystemEntity.type(root.path, followLinks: false);
  if (type == FileSystemEntityType.notFound) {
    await root.create(recursive: true);
  } else if (type != FileSystemEntityType.directory) {
    throw const FileSystemException('头像目录不可写');
  }

  // 同一批资料重试时复用已准备的资源。状态只引用写入完成的照片。
  final digest = sha256.convert(png);
  final name = 'avatar-legacy${digest.toString().substring(0, 32)}';
  for (var suffix = 0; ; suffix++) {
    final directory = Directory.fromUri(root.uri.resolve('$name$suffix/'));
    final photo = File.fromUri(directory.uri.resolve('photo.png'));
    final type = await FileSystemEntity.type(
      directory.path,
      followLinks: false,
    );
    if (type == FileSystemEntityType.notFound) {
      final temporary = await root.createTemp('.legacy-avatar-');
      try {
        await File.fromUri(temporary.uri.resolve('photo.png'))
            .writeAsBytes(png, flush: true);
        await temporary.rename(directory.path);
        return 'image:${photo.path}';
      } finally {
        if (await temporary.exists()) await temporary.delete(recursive: true);
      }
    }
    if (type != FileSystemEntityType.directory ||
        await FileSystemEntity.type(photo.path, followLinks: false) !=
            FileSystemEntityType.file) {
      continue;
    }
    try {
      if (sha256.convert(await _readBounded(photo, _maxAvatarBytes)) ==
          digest) {
        return 'image:${photo.path}';
      }
    } on FormatException {
      continue;
    }
  }
}

String _cardMetadata(Map<String, dynamic> json) {
  final opening = _text(json['first_mes']);
  final notes = _text(json['remark']);
  if (opening.trim().isEmpty && notes.trim().isEmpty) return '';
  return jsonEncode({
    'version': 2,
    'data': {
      'name': json['name'],
      if (opening.trim().isNotEmpty) 'first_mes': opening,
      if (notes.trim().isNotEmpty) 'creator_notes': notes,
    },
  });
}

const _personaSlots = {
  'mbti': (
    title: 'MBTI',
    start: '你的性格类型是 ',
    labels: {
      'INTJ': 'INTJ 建筑师',
      'INTP': 'INTP 逻辑学家',
      'ENTJ': 'ENTJ 指挥官',
      'ENTP': 'ENTP 辩论家',
      'INFJ': 'INFJ 提倡者',
      'INFP': 'INFP 调停者',
      'ENFJ': 'ENFJ 主人公',
      'ENFP': 'ENFP 竞选者',
      'ISTJ': 'ISTJ 物流师',
      'ISFJ': 'ISFJ 守卫者',
      'ESTJ': 'ESTJ 总经理',
      'ESFJ': 'ESFJ 执政官',
      'ISTP': 'ISTP 鉴赏家',
      'ISFP': 'ISFP 探险家',
      'ESTP': 'ESTP 企业家',
      'ESFP': 'ESFP 表演者',
    },
  ),
  'bigfive': (
    title: '大五人格',
    start: '你在大五人格上的突出维度是 ',
    labels: {
      'openness': '开放性',
      'conscientiousness': '尽责性',
      'extraversion': '外向性',
      'agreeableness': '宜人性',
      'neuroticism': '神经质',
    },
  ),
  'values': (
    title: '价值观',
    start: '你看重 ',
    labels: {
      'honesty': '诚实',
      'kindness': '善良',
      'curiosity': '好奇',
      'order': '秩序',
      'freedom': '自由',
      'achievement': '成就',
    },
  ),
  'attachment': (
    title: '依恋类型',
    start: '你的依恋风格是 ',
    labels: {
      'secure': '安全型（Secure）· 能自在地表达需求，也能接受对方的独立',
      'anxious': '焦虑型（Anxious-Preoccupied）· 需要频繁确认，怕被冷落',
      'avoidant': '回避型（Dismissive-Avoidant）· 习惯自己扛，太近会想退一步',
      'fearful': '恐惧型（Fearful-Avoidant）· 想靠近又怕受伤，容易反复',
      'disorganized': '混乱型（Disorganized）· 反应不稳定，看当下状态',
      'earned': '后天安全型（Earned-Secure）· 曾经不安全，靠经历慢慢稳下来',
    },
  ),
  'style': (
    title: '说话风格',
    start: '你的说话风格是 ',
    labels: {
      'terse': '简洁',
      'warm': '温和',
      'formal': '正式',
      'casual': '随意',
      'humorous': '幽默',
    },
  ),
};

List<OxPromptModule> _personaModules(Object? raw) {
  final persona = _map(raw);
  final slots = _map(persona['slots']);
  final modules = <OxPromptModule>[];
  void add(String id, String title, String content) {
    if (content.isEmpty) return;
    modules.add(
      OxPromptModule(
        id: 'mod_legacy_android_$id',
        title: title,
        category: '人设',
        content: content,
      ),
    );
  }

  for (final slot in _personaSlots.entries) {
    final enabled = _list(_map(slots[slot.key])['enabled']).toSet();
    final labels = [
      for (final label in slot.value.labels.entries)
        if (enabled.contains(label.key)) label.value,
    ];
    if (labels.isNotEmpty) {
      add(
        slot.key,
        slot.value.title,
        '${slot.value.start}${labels.join('、')}。',
      );
    }
  }
  final intense = _map(persona['intense']);
  if (_flag(intense['enabled'])) {
    final level = intense.containsKey('level') ? _number(intense['level']) : 1;
    final tension = switch (level) {
      1 => '关系张力：轻微。情绪起伏克制，冲突点到为止，留出缓冲。',
      2 => '关系张力：中等。情绪表达更直接，冲突会摊开说，但仍有分寸。',
      3 => '关系张力：强烈。情绪浓度高，冲突正面展开，允许激烈的措辞。',
      _ => '',
    };
    if (tension.isNotEmpty) {
      add(
        'intense',
        '关系张力',
        '$tension\n'
            '安全边界：不生成有害内容；不模拟真实人物；不描写自伤、暴力细节或违法指导。',
      );
    }
  }
  if (persona.containsKey('expression')) {
    add('expression', '表达方式', _expression(_map(persona['expression'])));
  }
  final anxious = _list(_map(slots['attachment'])['enabled'])
      .contains('anxious');
  add('disorder', '行为倾向', _disorder(_map(persona['disorder']), anxious));
  return modules;
}

String _expression(Map<String, dynamic> value) {
  final density = _int(value['exclamationPer100'], 5).clamp(1, 50);
  final cap = _int(value['exclamationCap'], 8).clamp(0, 50);
  final address = _int(value['sameAddressMax'], 2).clamp(1, 20);
  final particle = _int(value['sameParticleMax'], 3).clamp(1, 20);
  final sentence = switch (value['sentenceLength']) {
    'medium' => '中等长度',
    'long' => '偏长',
    _ => '短句',
  };
  final emoji = switch (value['emojiUsage']) {
    'none' => '不用',
    'frequent' => '常用',
    _ => '偶尔用',
  };
  return '表达方式：每 100 字最多 $density 个感叹号（总数 ≤ $cap）· '
      '同一称呼 ≤ $address 次 · 同一语气词 ≤ $particle 连 · 句子$sentence · 表情$emoji。';
}

String _disorder(Map<String, dynamic> value, bool anxious) {
  const descriptions = {
    'bpd': '边缘型（BPD）——情绪波动大，强烈害怕被抛弃，身份不稳定',
    'npd': '自恋型（NPD）——以自我为中心，需要被赞美，较难共情他人',
    'hpd': '表演型（HPD）——情绪表达夸张，强烈寻求关注',
    'aspd': '反社会型（ASPD）——倾向无视规则，缺乏悔意',
  };
  final enabled = _list(value['enabled']).toSet();
  final selected = [
    for (final entry in descriptions.entries)
      if (enabled.contains(entry.key)) entry.value,
  ];
  if (selected.isEmpty) return '';
  final level = switch (value['level']) {
    'mild' => '轻度',
    'severe' => '重度',
    _ => '中度',
  };
  return '行为倾向（$level）：${selected.join('；')}。\n'
      '此模块仅用于角色扮演，不构成医学诊断。'
      '${enabled.contains('bpd') && anxious ? '\n边缘型与依恋焦虑型都涉及「害怕被抛弃」，按障碍型优先，不重复描述。' : ''}';
}
