import 'package:orionekox/core/services/harness/harness_terminal.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';

class OxNamedDesktopChatStateException extends FormatException {
  const OxNamedDesktopChatStateException(super.message);
}

/// 命名 Provider 会话使用旧版不会读取的状态区，逻辑状态仍按会话归属读写。
abstract final class OxNamedDesktopChatState {
  static const key = 'chatNamedDesktopSessions';
  static const historyMarker = 'namedDesktopProfileHistory';
  static const _deferredReplaysKey = 'chatDeferredNamedHarnessReplays';
  static const _selectionKeys = ['sessionId', 'activeChatSessionId'];
  static const perSessionKeys = [
    'chatMessages',
    'chatDrafts',
    'chatPendingAttachments',
    'chatQuoteDrafts',
  ];

  static String? _id(Object? row) => row is Map && row['id'] is String
      ? row['id'] as String
      : null;

  static String? _replayOwner(Object? row) => row is Map && row['owner'] is String
      ? row['owner'] as String
      : null;

  static bool protectsSession(Object? row) {
    final id = _id(row);
    if (id == null || id.isEmpty || OxHarnessTerminalPreview.isTerminalOwner(id)) {
      return false;
    }
    return switch (row) {
      {historyMarker: true} => true,
      {'desktopProjectRoute': {'profile': final String profile}} =>
        profile.isNotEmpty && profile != oxHarnessDefaultProviderProfile,
      _ => false,
    };
  }

  static bool needsIsolation(Map<String, dynamic> state) {
    final rows = state['chatSessions'];
    return rows is List && rows.any(protectsSession);
  }

  static Map<String, dynamic> encode(Map<String, dynamic> state) {
    if (state.containsKey(key)) state = decode(state);
    final rows = state['chatSessions'];
    if (rows is! List) return state;
    final isolated = rows.where(protectsSession).toList();
    if (isolated.isEmpty) {
      if (!state.containsKey(_deferredReplaysKey)) return state;
      return Map.of(state)..remove(_deferredReplaysKey);
    }
    final ids = isolated.map(_id).toSet();
    final visible = rows.where((row) => !protectsSession(row)).toList();
    if (ids.length != isolated.length || visible.any((row) => ids.contains(_id(row)))) {
      throw const OxNamedDesktopChatStateException('命名 Provider 会话与普通会话的标识重复。');
    }
    final packed = Map<String, dynamic>.of(state)..remove(_deferredReplaysKey);
    final section = <String, dynamic>{
      'version': 1,
      'chatSessions': isolated,
      'order': rows.map(_id).whereType<String>().toList(),
    };
    packed[key] = section;
    packed['chatSessions'] = visible;
    for (final field in perSessionKeys) {
      final data = state[field];
      if (data is! Map) continue;
      final keep = Map<String, dynamic>.from(data);
      final private = <String, dynamic>{};
      for (final id in ids.whereType<String>()) {
        if (keep.containsKey(id)) private[id] = keep.remove(id);
      }
      packed[field] = keep;
      if (private.isNotEmpty) section[field] = private;
    }
    final deferredReplays = <String, dynamic>{};
    if (state[_deferredReplaysKey] case final Map replays) {
      for (final entry in replays.entries) {
        if (ids.contains(entry.key) && _replayOwner(entry.value) == entry.key) {
          deferredReplays[entry.key as String] = entry.value;
        }
      }
    }
    final primary = state['chatHarnessReplay'];
    final owner = _replayOwner(primary);
    if (owner != null && ids.contains(owner)) {
      section['replay'] = primary;
      deferredReplays.remove(owner);
      packed['chatHarnessReplay'] = null;
    }
    if (deferredReplays.isNotEmpty) section['deferredReplays'] = deferredReplays;

    final hiddenSelection = <String, dynamic>{
      for (final field in _selectionKeys)
        if (ids.contains(state[field])) field: state[field],
    };
    var fallback = visible.whereType<Map>().where((row) {
      final id = _id(row);
      return id != null && id.isNotEmpty && !OxHarnessTerminalPreview.isTerminalOwner(id);
    }).firstOrNull;
    if (fallback == null) {
      final knownIds = rows.map(_id).toSet();
      var stamp = DateTime.now().microsecondsSinceEpoch;
      while (knownIds.contains('s_downgrade_$stamp')) {
        stamp++;
      }
      fallback = <String, dynamic>{
        'id': 's_downgrade_$stamp',
        'title': '新对话',
        'agentId': state['agentId'] is String ? state['agentId'] : 'ox',
        'updatedAt': '刚刚',
        'modelOverride': '',
      };
      visible.add(fallback);
      section['placeholder'] = fallback;
    }
    if (hiddenSelection.isNotEmpty) {
      for (final field in hiddenSelection.keys) {
        packed[field] = fallback['id'];
      }
      section['selection'] = hiddenSelection;
      section['visibleSelection'] = fallback['id'];
      if (state.containsKey('agentId')) section['agentId'] = state['agentId'];
      if (hiddenSelection.containsKey('sessionId') || state['sessionId'] == null) {
        packed['agentId'] = fallback['agentId'];
      }
    }
    return packed;
  }

  static Map<String, dynamic> decode(Map<String, dynamic> state) {
    if (!state.containsKey(key)) return state;
    final section = state[key];
    if (section is! Map || section['version'] != 1 || section['chatSessions'] is! List) {
      throw const OxNamedDesktopChatStateException('无法读取命名 Provider 会话状态。');
    }
    final isolated = section['chatSessions'] as List;
    if (isolated.any((row) => !protectsSession(row))) {
      throw const OxNamedDesktopChatStateException('命名 Provider 会话状态不完整。');
    }
    final ids = isolated.map(_id).toSet();
    final visible = state['chatSessions'];
    if (ids.length != isolated.length ||
        (visible is List && visible.any((row) => ids.contains(_id(row)))) ||
        ids.contains(_replayOwner(state['chatHarnessReplay']))) {
      throw const OxNamedDesktopChatStateException('命名 Provider 会话与普通会话的标识重复。');
    }
    final restored = Map<String, dynamic>.of(state)..remove(key);
    for (final field in perSessionKeys) {
      final public = state[field];
      if (public is Map && public.keys.any(ids.contains)) {
        throw const OxNamedDesktopChatStateException('命名 Provider 会话与普通会话的附属数据重复。');
      }
      final private = section[field];
      if (private == null) continue;
      if (private is! Map || private.keys.any((id) => !ids.contains(id))) {
        throw const OxNamedDesktopChatStateException('命名 Provider 会话附属数据的归属无效。');
      }
      restored[field] = {
        if (public is Map) ...Map<String, dynamic>.from(public),
        ...Map<String, dynamic>.from(private),
      };
    }

    final placeholder = section['placeholder'];
    final placeholderId = _id(placeholder);
    final publicRows = visible is List ? List<dynamic>.of(visible) : <dynamic>[];
    final blank = placeholderId != null &&
        placeholder is Map &&
        _isBlankPlaceholder(state, publicRows, placeholderId, placeholder);
    if (blank) publicRows.removeWhere((row) => _id(row) == placeholderId);
    restored['chatSessions'] = _restoreOrder(publicRows, isolated, section['order']);
    final legacySelection = state['sessionId'] ?? state['activeChatSessionId'];
    if (section['selection'] case final Map selection
        when legacySelection == section['visibleSelection'] &&
            (legacySelection != placeholderId || blank)) {
      for (final field in _selectionKeys) {
        if (ids.contains(selection[field])) restored[field] = selection[field];
      }
      if (section.containsKey('agentId')) restored['agentId'] = section['agentId'];
    }
    if (blank) {
      for (final field in _selectionKeys) {
        if (restored[field] == placeholderId) restored.remove(field);
      }
    }

    final pending = <String, dynamic>{};
    if (section['deferredReplays'] case final Map replays) {
      for (final entry in replays.entries) {
        if (!ids.contains(entry.key) || _replayOwner(entry.value) != entry.key) {
          throw const OxNamedDesktopChatStateException('命名 Provider 会话的待续收记录归属无效。');
        }
        pending[entry.key as String] = entry.value;
      }
    }
    final privateReplay = section['replay'];
    if (privateReplay != null) {
      final owner = _replayOwner(privateReplay);
      if (owner == null || !ids.contains(owner) || pending.containsKey(owner)) {
        throw const OxNamedDesktopChatStateException('命名 Provider 会话的待续收记录归属无效。');
      }
      if (restored['chatHarnessReplay'] == null) {
        restored['chatHarnessReplay'] = privateReplay;
      } else {
        pending[owner] = privateReplay;
      }
    }
    if (pending.isNotEmpty) restored[_deferredReplaysKey] = pending;
    return restored;
  }

  static bool _isBlankPlaceholder(
    Map<String, dynamic> state, List rows, String id, Map placeholder,
  ) {
    final matches = rows.where((row) => _id(row) == id).whereType<Map>().toList();
    if (matches.length != 1) return false;
    final row = matches.single;
    return row.length == placeholder.length &&
        placeholder.entries.every((entry) => row[entry.key] == entry.value) &&
        _replayOwner(state['chatHarnessReplay']) != id &&
        perSessionKeys.every((field) {
          final data = state[field];
          final value = data is Map ? data[id] : null;
          return value == null || value is List && value.isEmpty || value == '';
        });
  }

  static List<dynamic> _restoreOrder(List visible, List isolated, Object? order) {
    if (order is! List) return [...visible, ...isolated];
    final positions = <String, int>{
      for (final (index, id) in order.indexed)
        if (id is String) id: index,
    };
    final result = <dynamic>[];
    var index = 0;
    for (final row in visible) {
      final position = positions[_id(row)];
      if (position != null) {
        while (index < isolated.length && (positions[_id(isolated[index])] ?? order.length) < position) {
          result.add(isolated[index++]);
        }
      }
      result.add(row);
    }
    result.addAll(isolated.skip(index));
    return result;
  }
}
