import 'dart:convert';

import 'package:material_ui/material_ui.dart';

/// 颜色字面量与整型 ARGB 解析工具。
abstract final class OxColorParser {
  static Color? tryParse(Object? raw) {
    if (raw == null) return null;
    if (raw is Color) return raw;
    if (raw is int) {
      return Color(_normalizeNumericArgb(raw));
    }
    if (raw is num) {
      return Color(_normalizeNumericArgb(raw.toInt()));
    }
    if (raw is! String) return null;

    final s = raw.trim();
    if (s.isEmpty) return null;

    final lower = s.toLowerCase();
    if (lower == 'transparent') return const Color(0x00000000);
    if (lower == 'black') return const Color(0xFF000000);
    if (lower == 'white') return const Color(0xFFFFFFFF);

    if (s.startsWith('#')) {
      final hex = s.substring(1);
      if (hex.length == 3) {
        final r = int.tryParse(hex[0], radix: 16);
        final g = int.tryParse(hex[1], radix: 16);
        final b = int.tryParse(hex[2], radix: 16);
        if (r == null || g == null || b == null) return null;
        return Color.fromARGB(255, r * 17, g * 17, b * 17);
      }
      if (hex.length == 6) {
        final rgb = int.tryParse(hex, radix: 16);
        if (rgb == null) return null;
        return Color(0xFF000000 | rgb);
      }
      if (hex.length == 8) {
        final argb = int.tryParse(hex, radix: 16);
        if (argb == null) return null;
        return Color(argb);
      }
      return null;
    }

    if (lower.startsWith('0x')) {
      final hex = s.substring(2);
      if (hex.length == 6) {
        final rgb = int.tryParse(hex, radix: 16);
        if (rgb == null) return null;
        return Color(0xFF000000 | rgb);
      }
      if (hex.length == 8) {
        final argb = int.tryParse(hex, radix: 16);
        if (argb == null) return null;
        return Color(argb);
      }
      return null;
    }

    if (lower.startsWith('rgba(') && s.endsWith(')')) {
      final parts = s.substring(5, s.length - 1).split(',');
      if (parts.length != 4) return null;
      final r = int.tryParse(parts[0].trim());
      final g = int.tryParse(parts[1].trim());
      final b = int.tryParse(parts[2].trim());
      final a = double.tryParse(parts[3].trim());
      if (r == null || g == null || b == null || a == null) return null;
      final alpha = (a.clamp(0.0, 1.0) * 255.0).round();
      return Color.fromARGB(
        alpha,
        r.clamp(0, 255),
        g.clamp(0, 255),
        b.clamp(0, 255),
      );
    }

    if (lower.startsWith('rgb(') && s.endsWith(')')) {
      final parts = s.substring(4, s.length - 1).split(',');
      if (parts.length != 3) return null;
      final r = int.tryParse(parts[0].trim());
      final g = int.tryParse(parts[1].trim());
      final b = int.tryParse(parts[2].trim());
      if (r == null || g == null || b == null) return null;
      return Color.fromARGB(
        255,
        r.clamp(0, 255),
        g.clamp(0, 255),
        b.clamp(0, 255),
      );
    }

    return null;
  }

  static int parseArgb(Object? raw, int fallback) {
    final parsed = tryParse(raw);
    return parsed?.toARGB32() ?? fallback;
  }

  static bool isColorLiteral(Object? raw) => tryParse(raw) != null;

  static String toHexArgb(int argb) {
    final u = argb & 0xFFFFFFFF;
    return '#${u.toRadixString(16).toUpperCase().padLeft(8, '0')}';
  }

  static String toHexRgb(int argb) {
    final u = argb & 0x00FFFFFF;
    return '#${u.toRadixString(16).toUpperCase().padLeft(6, '0')}';
  }

  static int _normalizeNumericArgb(int raw) {
    final u = raw & 0xFFFFFFFF;
    if (u == 0) return 0x00000000;
    if ((u & 0xFF000000) == 0) {
      return 0xFF000000 | u;
    }
    return u;
  }
}

/// 皮肤作用域定位键（全局 / 会话 / Agent / 单条消息）。
@immutable
class OxSkinScopeKey {
  const OxSkinScopeKey({this.dialogId, this.agentId, this.messageId});

  static const OxSkinScopeKey global = OxSkinScopeKey();

  factory OxSkinScopeKey.ofDialog(String dialogId) =>
      OxSkinScopeKey(dialogId: dialogId);

  factory OxSkinScopeKey.ofAgent(String agentId, {String? dialogId}) =>
      OxSkinScopeKey(dialogId: dialogId, agentId: agentId);

  factory OxSkinScopeKey.ofMessage(
    String messageId, {
    String? dialogId,
    String? agentId,
  }) => OxSkinScopeKey(
    dialogId: dialogId,
    agentId: agentId,
    messageId: messageId,
  );

  final String? dialogId;
  final String? agentId;
  final String? messageId;
}

/// 多层皮肤文档合并与晚绑定令牌解析。
abstract final class OxSkinMerger {
  static const int _maxRefDepth = 16;

  /// 逐键深合并两层映射：数组整体替换，显式 null 删除本层覆盖回到下层继承。
  static Map<String, dynamic> merge(
    Map<String, dynamic>? base,
    Map<String, dynamic>? overlay,
  ) {
    if (base == null) {
      return overlay == null
          ? <String, dynamic>{}
          : _stripExplicitNulls(deepCopyMap(overlay));
    }
    if (overlay == null) return deepCopyMap(base);

    final out = deepCopyMap(base);
    for (final entry in overlay.entries) {
      final k = entry.key;
      final ov = entry.value;
      if (ov == null) {
        out.remove(k);
        continue;
      }
      final bv = out[k];
      if (ov is Map && bv is Map) {
        out[k] = merge(_asStringMap(bv), _asStringMap(ov));
      } else if (ov is List) {
        out[k] = deepCopyList(ov);
      } else if (ov is Map) {
        out[k] = _stripExplicitNulls(deepCopyMap(_asStringMap(ov)));
      } else {
        out[k] = ov;
      }
    }
    return out;
  }

  /// 按七层优先级合并皮肤文档：默认 -> basedOn -> overlays -> 全局微调 -> 会话/Agent/消息作用域。
  static Map<String, dynamic> mergeDocument({
    Map<String, dynamic>? defaults,
    List<Map<String, dynamic>>? basedOn,
    List<Map<String, dynamic>>? overlays,
    Map<String, dynamic>? userGlobal,
    List<Map<String, dynamic>>? scopeChain,
  }) {
    var out = defaults == null ? <String, dynamic>{} : deepCopyMap(defaults);
    if (basedOn != null) {
      for (final layer in basedOn) {
        out = merge(out, layer);
      }
    }
    if (overlays != null) {
      for (final layer in overlays) {
        out = merge(out, layer);
      }
    }
    if (userGlobal != null) {
      out = merge(out, userGlobal);
    }
    if (scopeChain != null) {
      for (final layer in scopeChain) {
        out = merge(out, layer);
      }
    }
    return out;
  }

  /// 解析 `$token.*` 点分路径引用与 `{light, dark}` 模式分支。
  static Map<String, dynamic> resolveTokens(
    Map<String, dynamic> doc,
    Map<String, dynamic> tokens, {
    required bool dark,
  }) {
    return _resolveNode(doc, tokens, dark, 0);
  }

  static Object? lookupToken(Map<String, dynamic> tokens, String path) {
    final parts = path.split('.');
    Object? node = tokens;
    for (final part in parts) {
      if (node is! Map) return null;
      if (!node.containsKey(part)) return null;
      node = node[part];
    }
    return node;
  }

  static Map<String, dynamic> deepCopyMap(Map<String, dynamic> source) {
    final out = <String, dynamic>{};
    for (final entry in source.entries) {
      final v = entry.value;
      if (v is Map) {
        out[entry.key] = deepCopyMap(_asStringMap(v));
      } else if (v is List) {
        out[entry.key] = deepCopyList(v);
      } else {
        out[entry.key] = v;
      }
    }
    return out;
  }

  static List<dynamic> deepCopyList(List<dynamic> source) {
    final out = <dynamic>[];
    for (final item in source) {
      if (item is Map) {
        out.add(deepCopyMap(_asStringMap(item)));
      } else if (item is List) {
        out.add(deepCopyList(item));
      } else {
        out.add(item);
      }
    }
    return out;
  }

  static Map<String, dynamic> _stripExplicitNulls(Map<String, dynamic> input) {
    final out = <String, dynamic>{};
    for (final entry in input.entries) {
      if (entry.value == null) continue;
      if (entry.value is Map) {
        out[entry.key] = _stripExplicitNulls(_asStringMap(entry.value as Map));
      } else {
        out[entry.key] = entry.value;
      }
    }
    return out;
  }

  static Map<String, dynamic> _resolveNode(
    Map<String, dynamic> node,
    Map<String, dynamic> tokens,
    bool dark,
    int depth,
  ) {
    if (depth > _maxRefDepth) return <String, dynamic>{};
    final out = <String, dynamic>{};
    for (final entry in node.entries) {
      final k = entry.key;
      final v = entry.value;
      if (v == null) continue;
      if (v is Map) {
        final sub = _asStringMap(v);
        if (sub.length == 2 &&
            sub.containsKey('light') &&
            sub.containsKey('dark')) {
          final picked = sub[dark ? 'dark' : 'light'];
          final resolved = _resolveValue(picked, tokens, dark, depth + 1);
          if (resolved != null) out[k] = resolved;
          continue;
        }
        out[k] = _resolveNode(sub, tokens, dark, depth + 1);
      } else if (v is List) {
        out[k] = _resolveArray(v, tokens, dark, depth + 1);
      } else {
        final resolved = _resolveValue(v, tokens, dark, depth + 1);
        if (resolved != null) out[k] = resolved;
      }
    }
    return out;
  }

  static List<dynamic> _resolveArray(
    List<dynamic> arr,
    Map<String, dynamic> tokens,
    bool dark,
    int depth,
  ) {
    final out = <dynamic>[];
    for (final v in arr) {
      if (v == null) continue;
      if (v is Map) {
        out.add(_resolveNode(_asStringMap(v), tokens, dark, depth + 1));
      } else if (v is List) {
        out.add(_resolveArray(v, tokens, dark, depth + 1));
      } else {
        final resolved = _resolveValue(v, tokens, dark, depth + 1);
        if (resolved != null) out.add(resolved);
      }
    }
    return out;
  }

  static Object? _resolveValue(
    Object? value,
    Map<String, dynamic> tokens,
    bool dark,
    int depth,
  ) {
    if (value == null) return null;
    if (value is! String) return value;
    if (depth > _maxRefDepth) return null;
    if (!value.startsWith(r'$token.')) return value;

    final path = value.substring(r'$token.'.length);
    final found = lookupToken(tokens, path);
    if (found == null) return null;
    if (found is Map) {
      final map = _asStringMap(found);
      if (map.length == 2 &&
          map.containsKey('light') &&
          map.containsKey('dark')) {
        return _resolveValue(
          map[dark ? 'dark' : 'light'],
          tokens,
          dark,
          depth + 1,
        );
      }
      return map;
    }
    if (found is String) {
      return _resolveValue(found, tokens, dark, depth + 1);
    }
    return found;
  }

  static Map<String, dynamic> _asStringMap(Map<dynamic, dynamic> raw) {
    return <String, dynamic>{
      for (final e in raw.entries) e.key.toString(): e.value,
    };
  }
}

/// 统一皮肤文档模型（对应 `oxskin/1` 十个顶层字段）。
@immutable
class OxSkinDocument {
  OxSkinDocument({
    this.schema = schemaVersion,
    this.target = targetOxui,
    Map<String, dynamic>? meta,
    Map<String, dynamic>? tokens,
    Map<String, dynamic>? components,
    Map<String, dynamic>? shell,
    Map<String, dynamic>? terminal,
    Map<String, dynamic>? scopes,
    Map<String, dynamic>? instances,
    Map<String, dynamic>? extensions,
  }) : meta = Map<String, dynamic>.unmodifiable(
         OxSkinMerger.deepCopyMap(meta ?? const <String, dynamic>{}),
       ),
       tokens = Map<String, dynamic>.unmodifiable(
         OxSkinMerger.deepCopyMap(tokens ?? const <String, dynamic>{}),
       ),
       components = Map<String, dynamic>.unmodifiable(
         OxSkinMerger.deepCopyMap(components ?? const <String, dynamic>{}),
       ),
       shell = Map<String, dynamic>.unmodifiable(
         OxSkinMerger.deepCopyMap(shell ?? const <String, dynamic>{}),
       ),
       terminal = Map<String, dynamic>.unmodifiable(
         OxSkinMerger.deepCopyMap(terminal ?? const <String, dynamic>{}),
       ),
       scopes = Map<String, dynamic>.unmodifiable(
         OxSkinMerger.deepCopyMap(scopes ?? const <String, dynamic>{}),
       ),
       instances = Map<String, dynamic>.unmodifiable(
         OxSkinMerger.deepCopyMap(instances ?? const <String, dynamic>{}),
       ),
       extensions = Map<String, dynamic>.unmodifiable(
         OxSkinMerger.deepCopyMap(extensions ?? const <String, dynamic>{}),
       );

  static const String schemaVersion = 'oxskin/1';
  static const String targetOxui = 'oxui';

  static const Set<String> canonicalTopKeys = <String>{
    'schema',
    'target',
    'meta',
    'tokens',
    'components',
    'shell',
    'terminal',
    'scopes',
    'instances',
    'extensions',
  };

  final String schema;
  final String target;
  final Map<String, dynamic> meta;
  final Map<String, dynamic> tokens;
  final Map<String, dynamic> components;
  final Map<String, dynamic> shell;
  final Map<String, dynamic> terminal;
  final Map<String, dynamic> scopes;
  final Map<String, dynamic> instances;
  final Map<String, dynamic> extensions;

  String get id => meta['id']?.toString() ?? '';
  String get name => meta['name']?.toString() ?? '';
  bool get isDark => meta['mode']?.toString() == 'dark';

  List<String> get basedOn => _stringList(meta['basedOn']);
  List<String> get overlays => _stringList(meta['overlays']);

  static List<String> _stringList(Object? raw) {
    if (raw is! List) return const <String>[];
    return <String>[
      for (final item in raw)
        if (item != null && item.toString().isNotEmpty) item.toString(),
    ];
  }

  Map<String, dynamic>? dialogScope(String? dialogId) {
    if (dialogId == null || dialogId.isEmpty) return null;
    final dialogs = scopes['dialog'];
    if (dialogs is! Map) return null;
    final entry = dialogs[dialogId];
    return entry is Map ? _toStringMap(entry) : null;
  }

  Map<String, dynamic>? agentScope(String? agentId) {
    if (agentId == null || agentId.isEmpty) return null;
    final agents = scopes['agent'];
    if (agents is! Map) return null;
    final entry = agents[agentId];
    return entry is Map ? _toStringMap(entry) : null;
  }

  Map<String, dynamic>? instanceScope(String? messageId) {
    if (messageId == null || messageId.isEmpty) return null;
    final msgs = instances['message'];
    if (msgs is! Map) return null;
    final entry = msgs[messageId];
    if (entry is! Map) return null;
    final comps = entry['components'];
    return comps is Map ? _toStringMap(comps) : null;
  }

  OxSkinDocument withDialogScope(
    String dialogId,
    Map<String, dynamic>? componentOverrides,
  ) {
    return copyWith(
      scopes: _putScope(scopes, 'dialog', dialogId, componentOverrides),
    );
  }

  OxSkinDocument withAgentScope(
    String agentId,
    Map<String, dynamic>? componentOverrides,
  ) {
    return copyWith(
      scopes: _putScope(scopes, 'agent', agentId, componentOverrides),
    );
  }

  OxSkinDocument withInstanceScope(
    String messageId,
    Map<String, dynamic>? componentOverrides,
  ) {
    Map<String, dynamic>? wrapped;
    if (componentOverrides != null && componentOverrides.isNotEmpty) {
      wrapped = <String, dynamic>{
        'components': OxSkinMerger.deepCopyMap(componentOverrides),
      };
    }
    return copyWith(
      instances: _putScope(instances, 'message', messageId, wrapped),
    );
  }

  List<String> scopeIds(String kind) {
    final src = kind == 'message' ? instances : scopes;
    final bucket = src[kind];
    if (bucket is! Map) return const <String>[];
    final ids = bucket.keys.map((k) => k.toString()).toList()..sort();
    return ids;
  }

  List<Map<String, dynamic>> scopeChain(OxSkinScopeKey? scope) {
    if (scope == null) return const <Map<String, dynamic>>[];
    final chain = <Map<String, dynamic>>[];
    final dialog = dialogScope(scope.dialogId);
    if (dialog != null) chain.add(<String, dynamic>{'components': dialog});
    final agent = agentScope(scope.agentId);
    if (agent != null) chain.add(<String, dynamic>{'components': agent});
    final instance = instanceScope(scope.messageId);
    if (instance != null) chain.add(<String, dynamic>{'components': instance});
    return chain;
  }

  OxSkinDocument copy() => OxSkinDocument.fromJson(toJson());

  OxSkinDocument copyWith({
    String? schema,
    String? target,
    Map<String, dynamic>? meta,
    Map<String, dynamic>? tokens,
    Map<String, dynamic>? components,
    Map<String, dynamic>? shell,
    Map<String, dynamic>? terminal,
    Map<String, dynamic>? scopes,
    Map<String, dynamic>? instances,
    Map<String, dynamic>? extensions,
  }) {
    return OxSkinDocument(
      schema: schema ?? this.schema,
      target: target ?? this.target,
      meta: meta ?? this.meta,
      tokens: tokens ?? this.tokens,
      components: components ?? this.components,
      shell: shell ?? this.shell,
      terminal: terminal ?? this.terminal,
      scopes: scopes ?? this.scopes,
      instances: instances ?? this.instances,
      extensions: extensions ?? this.extensions,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'schema': schema,
      'target': target,
      'meta': OxSkinMerger.deepCopyMap(meta),
      'tokens': OxSkinMerger.deepCopyMap(tokens),
      'components': OxSkinMerger.deepCopyMap(components),
      'shell': OxSkinMerger.deepCopyMap(shell),
      'terminal': OxSkinMerger.deepCopyMap(terminal),
      'scopes': OxSkinMerger.deepCopyMap(scopes),
      'instances': OxSkinMerger.deepCopyMap(instances),
      'extensions': OxSkinMerger.deepCopyMap(extensions),
    };
  }

  String toJsonString({bool pretty = false}) {
    if (pretty) {
      return const JsonEncoder.withIndent('  ').convert(toJson());
    }
    return jsonEncode(toJson());
  }

  factory OxSkinDocument.fromJson(Map<String, dynamic>? json) {
    if (json == null) return OxSkinDocument();
    final rawTarget = json['target']?.toString() ?? targetOxui;
    final baseExtensions = _optMap(json['extensions']);
    if (rawTarget != targetOxui) {
      baseExtensions.putIfAbsent('sourceTarget', () => rawTarget);
    }
    for (final entry in json.entries) {
      if (!canonicalTopKeys.contains(entry.key)) {
        baseExtensions[entry.key] = entry.value;
      }
    }
    return OxSkinDocument(
      schema: json['schema']?.toString() ?? schemaVersion,
      target: targetOxui,
      meta: _optMap(json['meta']),
      tokens: _optMap(json['tokens']),
      components: _optMap(json['components']),
      shell: _optMap(json['shell']),
      terminal: _optMap(json['terminal']),
      scopes: _optMap(json['scopes']),
      instances: _optMap(json['instances']),
      extensions: baseExtensions,
    );
  }

  static Map<String, dynamic> _optMap(Object? raw) {
    if (raw is Map) {
      return OxSkinMerger.deepCopyMap(_toStringMap(raw));
    }
    return <String, dynamic>{};
  }

  static Map<String, dynamic> _toStringMap(Map<dynamic, dynamic> raw) {
    return <String, dynamic>{
      for (final e in raw.entries) e.key.toString(): e.value,
    };
  }

  static Map<String, dynamic> _putScope(
    Map<String, dynamic> root,
    String kind,
    String id,
    Map<String, dynamic>? payload,
  ) {
    if (id.isEmpty) return OxSkinMerger.deepCopyMap(root);
    final out = OxSkinMerger.deepCopyMap(root);
    final remove = payload == null || payload.isEmpty;
    final rawBucket = out[kind];
    Map<String, dynamic> bucket;
    if (rawBucket is Map) {
      bucket = OxSkinMerger.deepCopyMap(_toStringMap(rawBucket));
    } else {
      if (remove) return out;
      bucket = <String, dynamic>{};
    }
    if (remove) {
      bucket.remove(id);
    } else {
      bucket[id] = OxSkinMerger.deepCopyMap(payload);
    }
    if (bucket.isEmpty) {
      out.remove(kind);
    } else {
      out[kind] = bucket;
    }
    return out;
  }
}
