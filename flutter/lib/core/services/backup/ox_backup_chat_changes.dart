import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../chat_features/ox_local_compaction.dart';
import '../credentials/ox_credential_vault.dart';

typedef _ChatRow = ({String session, Object? message});
typedef _Revision = ({String? from, String? to});

/// 聊天归属与压缩摘要合并后，实际将写入的会话和消息变化。
class OxBackupChatChanges {
  const OxBackupChatChanges._(this._changes);
  static const empty = OxBackupChatChanges._({});
  final Map<_ChatRow, _Revision> _changes;

  int get entries => _changes.length;
  int get conflicts =>
      _changes.values.where((change) => change.from != null).length;

  bool matches(OxBackupChatChanges other) =>
      OxStateSecretCodec.deepEquals(_changes, other._changes);

  String summary({bool applied = false}) {
    var sessions = 0, metadata = 0, added = 0, changed = 0, removed = 0;
    final affected = <String>{};
    for (final entry in _changes.entries) {
      if (entry.key.message == null) {
        if (entry.value.from == null) {
          sessions++;
        } else {
          metadata++;
        }
      } else if (entry.value.from == null) {
        added++;
      } else if (entry.value.to == null) {
        removed++;
      } else {
        changed++;
        affected.add(entry.key.session);
      }
    }
    final verb = applied ? '已' : '将';
    return [
      if (sessions > 0) '${verb}新增 $sessions 个会话',
      if (metadata > 0) '${verb}更新 $metadata 个会话的资料',
      if (added > 0) '${verb}新增 $added 条消息',
      if (changed > 0) '${verb}覆盖 ${affected.length} 个会话中的 $changed 条消息',
      if (removed > 0) '${verb}移除 $removed 条消息',
    ].join('，');
  }

  static OxBackupChatChanges inspect(Map current, Map incoming, Map merged) {
    if (!incoming.containsKey('chatMessages') &&
        !incoming.containsKey('chatSessions')) {
      return empty;
    }
    final changes = <_ChatRow, _Revision>{};
    void compare(_ChatRow key, Object? before, Object? after) {
      if (OxStateSecretCodec.deepEquals(before, after)) return;
      changes[key] = (from: _fingerprint(before), to: _fingerprint(after));
    }

    Map<Object, Object?> rows(Object? list, {bool messages = false}) {
      final indexed = <Object, Object?>{};
      var anonymous = 0;
      if (list is List) {
        for (final row in list) {
          final id = row is Map ? row['id']?.toString() ?? '' : '';
          final Object key = id.isEmpty ? anonymous++ : id;
          final archive = row is Map ? row[OxLocalCompaction.key] : null;
          if (messages && row is Map && archive is Map) {
            // 摘要和原话分别计数，原话在可见列表与摘要间移动时保留身份。
            indexed[key] = Map.of(row)..remove(OxLocalCompaction.key);
            for (final original
                in (archive['messages'] as List? ?? const [])
                    .whereType<Map>()) {
              final originalId = original['id'];
              if (originalId is String) indexed[originalId] = original;
            }
          } else {
            indexed[key] = row;
          }
        }
      }
      return indexed;
    }

    final incomingSessions = incoming['chatSessions'];
    if (incomingSessions is List && incomingSessions.isNotEmpty) {
      final local = rows(current['chatSessions']);
      final result = rows(merged['chatSessions']);
      for (final entry in result.entries) {
        compare(
          (session: entry.key.toString(), message: null),
          local[entry.key],
          entry.value,
        );
      }
    }
    if (incoming['chatMessages'] case final Map conversations) {
      final local = current['chatMessages'];
      final result = merged['chatMessages'];
      for (final id in conversations.keys.whereType<String>()) {
        final before = rows(local is Map ? local[id] : null, messages: true);
        final after = rows(result is Map ? result[id] : null, messages: true);
        for (final key in {...before.keys, ...after.keys}) {
          compare((session: id, message: key), before[key], after[key]);
        }
      }
    }
    return changes.isEmpty
        ? empty
        : OxBackupChatChanges._(Map.unmodifiable(changes));
  }

  static String? _fingerprint(Object? value) {
    if (value == null) return null;
    Object? canonical(Object? item) {
      if (item is List) return item.map(canonical).toList();
      if (item is Map) {
        final keys = item.keys.cast<String>().toList()..sort();
        return {for (final key in keys) key: canonical(item[key])};
      }
      return item;
    }

    return sha256.convert(utf8.encode(jsonEncode(canonical(value)))).toString();
  }
}
