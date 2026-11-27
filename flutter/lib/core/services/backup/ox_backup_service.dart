import 'dart:convert';

import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';

/// 备份导出范围。
enum OxBackupScope {
  all('全部数据'),
  selectedAgent('指定 Agent'),
  settingsOnly('仅设置');

  const OxBackupScope(this.label);

  final String label;

  static OxBackupScope fromKey(String? key) {
    for (final s in OxBackupScope.values) {
      if (s.name == key) return s;
    }
    return OxBackupScope.all;
  }
}

/// 导入预检结果。
///
/// 预检只读：不写入任何数据，只报告将发生什么，供用户确认后再执行。
class OxBackupPreflight {
  const OxBackupPreflight({
    required this.ok,
    this.message = '',
    this.conflicts = 0,
    this.preservedLocal = 0,
    this.missingSources = 0,
    this.entries = 0,
  });

  /// 预检是否通过。
  final bool ok;

  /// 面向用户的说明。
  final String message;

  /// 将被覆盖的冲突项数量。
  final int conflicts;

  /// 将保留的本地新增项数量。
  final int preservedLocal;

  /// 缺失原件数量。
  final int missingSources;

  /// 备份内的条目总数。
  final int entries;

  /// 是否需要在导入前提示用户。
  bool get needsConfirmation => conflicts > 0 || missingSources > 0;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'ok': ok,
        'message': message,
        'conflicts': conflicts,
        'preservedLocal': preservedLocal,
        'missingSources': missingSources,
        'entries': entries,
      };
}

/// 备份服务：导出快照、预检导入、执行导入。
///
/// 事实来源是全局状态容器里的持久化数据；这里只负责选取范围、生成快照
/// 与核对导入影响，不新增存储层。
class OxBackupService {
  OxBackupService({required this.readState, this.readMemory});

  /// 读取当前完整状态；由调用方注入，避免服务自己持有存储。
  final Map<String, dynamic> Function() readState;
  final Map<String, dynamic> Function()? readMemory;

  /// 按范围生成导出快照。
  ///
  /// 设备绑定密文绝不解封为明文导出；若状态中存在未封装明文凭据，导出时一律剥离。
  Map<String, dynamic> exportSnapshot(OxBackupScope scope, {String agentId = ''}) {
    final state = OxStateSecretCodec.sanitizeForBackupExport(readState());
    if (state['mcpServers'] case final List servers) {
      state['mcpServers'] = [for (final s in servers.whereType<Map>()) Map<String, dynamic>.from(s)..remove('launchGrant')];
    }
    if (scope != OxBackupScope.settingsOnly) {
      if (readMemory != null) state['memoryStore'] = readMemory!();
      final agents = state['agents'];
      if (agents is List) {
        // 新快照显式记录空列表，恢复时可区分空配置与旧版缺失的字段。
        for (final agent in agents.whereType<Map<String, dynamic>>()) {
          agent.putIfAbsent('promptModules', () => const <Object?>[]);
          agent.putIfAbsent('disabledTools', () => const <String>[]);
        }
      }
    }
    final snapshot = <String, dynamic>{
      'format': 'orionekox.backup',
      'version': 1,
      'scope': scope.name,
      'exportedAt': DateTime.now().toIso8601String(),
    };

    switch (scope) {
      case OxBackupScope.all:
        snapshot['data'] = state;
      case OxBackupScope.settingsOnly:
        snapshot['data'] = <String, dynamic>{
          for (final key in _settingKeys)
            if (state.containsKey(key)) key: state[key],
        };
      case OxBackupScope.selectedAgent:
        snapshot['agentId'] = agentId;
        snapshot['data'] = <String, dynamic>{
          'agents': <dynamic>[
            for (final a in (state['agents'] as List<dynamic>? ?? <dynamic>[]))
              if (a is Map && a['id']?.toString() == agentId) a,
          ],
          'memoryStore': _memoryForAgent(state, agentId),
        };
    }
    return snapshot;
  }

  /// 导出为 JSON 字符串。
  String exportJson(OxBackupScope scope, {String agentId = ''}) =>
      jsonEncode(exportSnapshot(scope, agentId: agentId));

  /// 预检导入：只读核对，不写入。
  OxBackupPreflight preflight(String rawJson) {
    if (rawJson.trim().isEmpty) {
      return const OxBackupPreflight(ok: false, message: '备份内容为空');
    }
    Map<String, dynamic> decoded;
    try {
      final parsed = jsonDecode(rawJson);
      if (parsed is! Map<String, dynamic>) {
        return const OxBackupPreflight(ok: false, message: '备份格式不是对象');
      }
      decoded = parsed;
    } catch (_) {
      return const OxBackupPreflight(ok: false, message: '备份不是合法 JSON');
    }

    if (decoded['format'] != 'orionekox.backup') {
      return const OxBackupPreflight(ok: false, message: '不是本应用的备份文件');
    }
    final data = decoded['data'];
    if (data is! Map) {
      return const OxBackupPreflight(ok: false, message: '备份缺少数据段');
    }
    if (!_validAgentToolLists(data['agents'])) {
      return const OxBackupPreflight(ok: false, message: 'Agent 的停用工具列表格式有误');
    }

    final current = readState();
    var entries = 0;
    var conflicts = 0;
    var preserved = 0;
    var missing = 0;

    // 逐类核对：Agent 与 Provider 按 id 比对，记忆按 Agent 计数。
    for (final key in <String>['agents', 'providers']) {
      final incoming = data[key];
      if (incoming is! List) continue;
      final existing = current[key];
      final existingIds = <String>{};
      if (existing is List) {
        for (final item in existing) {
          if (item is Map) {
            final id = item['id']?.toString() ?? '';
            if (id.isNotEmpty) existingIds.add(id);
          }
        }
      }
      for (final item in incoming) {
        if (item is! Map) continue;
        entries++;
        final id = item['id']?.toString() ?? '';
        if (id.isEmpty) {
          missing++;
        } else if (existingIds.contains(id)) {
          conflicts++;
        } else {
          preserved++;
        }
      }
    }

    final memory = data['memoryStore'];
    if (memory is Map) {
      final agents = memory['agents'];
      if (agents is Map) {
        for (final list in agents.values) {
          if (list is List) entries += list.length;
        }
      }
    }

    return OxBackupPreflight(
      ok: true,
      message: '可导入 $entries 项',
      conflicts: conflicts,
      preservedLocal: preserved,
      missingSources: missing,
      entries: entries,
    );
  }

  /// 导入：把备份数据合并进当前状态。
  ///
  /// 返回合并后的状态；调用方负责写回。冲突项以备份为准，本地新增保留。
  Map<String, dynamic> merge(String rawJson) => prepareImport(rawJson).state;

  ({Map<String, dynamic> state, Map<String, dynamic>? incomingMemory})
  prepareImport(String rawJson) {
    final parsed = jsonDecode(rawJson);
    if (parsed is! Map<String, dynamic>) {
      throw const FormatException('备份格式不是对象');
    }
    final data = parsed['data'];
    if (data is! Map) {
      throw const FormatException('备份缺少数据段');
    }
    if (!_validAgentToolLists(data['agents'])) {
      throw const FormatException('Agent 的停用工具列表格式有误');
    }
    final merged = Map<String, dynamic>.of(readState());
    final incomingMemory = data['memoryStore'];
    if (incomingMemory is Map && readMemory != null) {
      merged['memoryStore'] = readMemory!();
    }
    for (final entry in data.entries) {
      final key = entry.key.toString();
      final incoming = key == 'mcpServers' && entry.value is List
          ? [for (final s in (entry.value as List).whereType<Map>()) Map<String, dynamic>.from(s)..remove('launchGrant')]
          : entry.value;
      merged[key] = _mergeValue(merged[key], incoming, <String>[key]);
    }
    return (
      state: merged,
      incomingMemory: incomingMemory is Map<String, dynamic>
          ? incomingMemory
          : null,
    );
  }

  bool _validAgentToolLists(dynamic agents) {
    if (agents is! List) return true;
    for (final agent in agents.whereType<Map>()) {
      if (!agent.containsKey('disabledTools')) continue;
      final tools = agent['disabledTools'];
      if (tools is! List || tools.any((t) => t is! String || t.trim().isEmpty)) {
        return false;
      }
    }
    return true;
  }

  /// 按对象键合并一个值。
  ///
  /// 规则：
  /// - List：按该路径下的**实际身份**合并，保留本地新增项
  /// - Map：递归逐键合并，**不整体替换**——否则 `memoryStore.agents` 里
  ///   其他 Agent 的记忆、`chatMessages` 里本地新增的会话都会丢失
  /// - 标量：备份值覆盖
  ///
  /// [path] 是从根到当前值的键路径，用于判断身份规则。
  dynamic _mergeValue(dynamic existing, dynamic incoming, [List<String> path = const []]) {
    if (incoming is List) {
      final keyOf = _identityKeyFor(path);
      final isEntityWithSecrets = path.length == 1 &&
          (path.single == 'providers' ||
              path.single == 'agents' ||
              path.single == 'mcpServers');
      final byKey = <String, dynamic>{};
      final withoutKey = <dynamic>[];
      if (existing is List) {
        for (final item in existing) {
          final k = keyOf(item);
          if (k.isNotEmpty) {
            byKey[k] = item;
            continue;
          }
          withoutKey.add(item);
        }
      }
      for (final item in incoming) {
        final k = keyOf(item);
        if (k.isNotEmpty) {
          if (isEntityWithSecrets &&
              byKey[k] is Map &&
              item is Map) {
            byKey[k] = _mergeEntity(
              path.single,
              Map<String, dynamic>.from(byKey[k] as Map),
              Map<String, dynamic>.from(item),
            );
          } else {
            byKey[k] = item;
          }
          continue;
        }
        withoutKey.add(item);
      }
      return <dynamic>[...byKey.values, ...withoutKey];
    }

    if (incoming is Map) {
      final base = existing is Map
          ? Map<String, dynamic>.from(existing)
          : <String, dynamic>{};
      for (final e in incoming.entries) {
        final k = e.key.toString();
        base[k] = _mergeValue(base[k], e.value, [...path, k]);
      }
      return base;
    }

    return incoming;
  }

  /// 按路径返回该 List 元素的身份键函数。
  ///
  /// 不同数据的身份规则不同，不能一律用 `id`：
  /// - 记忆记录：`id + layer`（同一 id 不同层级是两条独立记录）
  /// - 其他（会话、消息、Provider 等）：`id`
  String Function(dynamic) _identityKeyFor(List<String> path) {
    final joined = path.join('/');
    // memoryStore/agents/<agentId> 下的列表是记忆记录。
    if (joined.startsWith('memoryStore/agents/')) {
      return (dynamic item) {
        if (item is! Map) return '';
        final id = item['id']?.toString() ?? '';
        if (id.isEmpty) return '';
        final layer = item['layer']?.toString() ?? '';
        return layer.isEmpty ? id : '$id::$layer';
      };
    }
    return (dynamic item) {
      if (item is! Map) return '';
      return item['id']?.toString() ?? '';
    };
  }

  Map<String, dynamic> _mergeEntity(
    String collection,
    Map<String, dynamic> existing,
    Map<String, dynamic> incoming,
  ) {
    final merged = Map<String, dynamic>.of(incoming);
    if (collection == 'agents') {
      for (final key in const ['promptModules', 'disabledTools']) {
        if (!incoming.containsKey(key) && existing[key] is List) {
          merged[key] = existing[key];
        }
      }
    }
    if (collection == 'mcpServers' &&
        (incoming['command'] != existing['command'] || jsonEncode(incoming['arguments'] ?? []) != jsonEncode(existing['arguments'] ?? []))) {
      return merged..remove('headers')..remove('env');
    }
    final secretKeys = switch (collection) {
      'providers' => const <String>['apiKey', 'customHeaders'],
      'agents' => const <String>[
          'harnessToken',
          'harnessCustomHeaders',
          'harnessKeyPool',
          'apiKey',
        ],
      'mcpServers' => const <String>['headers', 'env'],
      _ => const <String>[],
    };
    for (final key in secretKeys) {
      final incVal = merged[key];
      final incEmpty = incVal == null ||
          (incVal is String && incVal.trim().isEmpty) ||
          (incVal is Map && incVal.isEmpty);
      final oldVal = existing[key];
      final oldHasValue = oldVal != null &&
          ((oldVal is String && oldVal.trim().isNotEmpty) ||
              (oldVal is Map && oldVal.isNotEmpty));
      if (incEmpty && oldHasValue) {
        merged[key] = oldVal;
      }
    }
    return merged;
  }

  static const List<String> _settingKeys = <String>[
    'theme',
    'defaultStartupRoot',
    'activeProviderId',
    'fontScale',
    'highContrast',
    'backgroundIntensity',
    'motion',
  ];

  Map<String, dynamic> _memoryForAgent(
    Map<String, dynamic> state,
    String agentId,
  ) {
    final memory = state['memoryStore'];
    if (memory is! Map) return <String, dynamic>{};
    final agents = memory['agents'];
    final list = agents is Map ? agents[agentId] : null;
    final reviews = memory['dreaming'];
    final review = reviews is Map ? reviews[agentId] : null;
    if (list is! List && review == null) return <String, dynamic>{};
    return <String, dynamic>{
      'agents': <String, dynamic>{if (list is List) agentId: list},
      if (review != null) 'dreaming': <String, dynamic>{agentId: review},
    };
  }
}
