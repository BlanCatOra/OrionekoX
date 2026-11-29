import 'dart:convert';

import '../chat_features/ox_local_compaction.dart';
import '../credentials/ox_credential_vault.dart';
import '../memory/ox_memory_record.dart';
import '../workflows/ox_workflow_store.dart';
import 'ox_backup_memory_sources.dart';

/// 保留本机聊天，将冲突的备份原话连同来源关系还原到独立会话。
class OxBackupChatSources {
  const OxBackupChatSources._(this.data, this.copies);

  final Map data;
  final Map<String, String> copies;

  static bool mayNeedCopies(Map current, Map incoming) {
    final local = OxWorkflowBackup.sessionOwners(current);
    final owners = OxWorkflowBackup.sessionOwners(incoming);
    return owners.isNotEmpty &&
        (owners.keys.any(local.containsKey) ||
            local.keys.any((id) => id.startsWith('s_backup_')));
  }

  static OxBackupChatSources plan(
    Map current,
    Map incoming,
    Object? localMemory,
  ) {
    final incomingMemory = incoming['memoryStore'];
    if (!OxBackupMemorySources.hasMemory(incomingMemory) &&
        !OxBackupMemorySources.hasMemory(localMemory)) {
      return OxBackupChatSources._(incoming, const {});
    }
    final local = OxWorkflowBackup.sessionOwners(current);
    final owners = OxWorkflowBackup.sessionOwners(incoming);
    final previousMessages = current['chatMessages'];
    final messages = incoming['chatMessages'];
    if (local.isEmpty || owners.isEmpty || messages is! Map) {
      return OxBackupChatSources._(incoming, const {});
    }
    final rows = incoming['chatSessions'] as List;
    final hasCopies = local.keys.any((id) => id.startsWith('s_backup_'));
    final copies = <String, String>{};
    final sessionRows =
        <String, ({String owner, Map session, List messages})>{};
    for (final row in rows.whereType<Map>()) {
      final id = row['id'];
      final owner = owners[id];
      final sourceRows = messages[id];
      if (id is! String || owner == null || sourceRows is! List) continue;
      if (sessionRows.containsKey(id)) {
        throw const FormatException('备份中的会话标识重复，无法核对记忆来源。');
      }
      sessionRows[id] = (owner: owner, session: row, messages: sourceRows);
      if (local.containsKey(id) &&
          (local[id] != owner ||
              _messageConflict(id, owner, previousMessages, sourceRows))) {
        copies[id] = _copyId(id, owner, sourceRows);
      } else if (hasCopies) {
        final copy = _copyId(id, owner, sourceRows);
        if (local.containsKey(copy)) copies[id] = copy;
      }
    }
    if (copies.isEmpty) return OxBackupChatSources._(incoming, const {});

    // 已有的分支也在备份中时，先保留它在本机原会话上的绑定。
    bool pointsToCopy(Map row, String owner) {
      if (row['activitySource'] case [String session, String _]
          when copies.containsKey(session) && owners[session] == owner) {
        return true;
      }
      if (row[OxLocalCompaction.key] case {'messages': List originals}) {
        return originals.whereType<Map>().any(
          (original) => pointsToCopy(original, owner),
        );
      }
      return false;
    }

    var expanded = true;
    while (expanded) {
      expanded = false;
      for (final entry in sessionRows.entries) {
        final id = entry.key;
        final (:owner, :session, messages: sourceRows) = entry.value;
        if (!local.containsKey(id) || copies.containsKey(id)) continue;
        final fork = session['replyFork'];
        if ((fork is Map &&
                fork['agent'] == owner &&
                copies.containsKey(fork['session']) &&
                owners[fork['session']] == owner) ||
            sourceRows.whereType<Map>().any(
              (row) => pointsToCopy(row, owner),
            )) {
          copies[id] = _copyId(id, owner, sourceRows);
          expanded = true;
        }
      }
    }

    final replay = incoming['chatHarnessReplay'];
    for (final entry in copies.entries) {
      final original = sessionRows[entry.key]!;
      if (entry.key.startsWith('s_terminal_') ||
          original.session['terminalSession'] != null ||
          original.session['terminalReplay'] != null) {
        throw const FormatException('备份中的终端会话与本机使用相同标识。请在无此会话的设备上恢复。');
      }
      if (replay is Map && replay['owner'] == entry.key) {
        throw const FormatException('备份中等待接续的会话与本机冲突。请结束源会话的接续后重新导出。');
      }
      if (owners.containsKey(entry.value) ||
          (local.containsKey(entry.value) &&
              local[entry.value] != original.owner)) {
        throw const FormatException('备份会话副本的标识冲突，暂时无法导入。');
      }
    }

    String relocate(String owner, String id) =>
        owners[id] == owner ? copies[id] ?? id : id;
    final memory = OxBackupMemorySources(relocate);
    final relocatedMemory = incomingMemory is Map
        ? memory.relocate(incomingMemory, localMemory)
        : null;
    for (final id in copies.keys) {
      final source = sessionRows[id]!;
      for (final row in source.messages.whereType<Map>()) {
        final turn = row['id'];
        final text = row['text'];
        if (turn is String && text is String && turn.startsWith('compact_')) {
          memory.registerSummary(source.owner, id, turn, text);
        }
      }
    }
    Map message(Map row, String owner, String session) {
      final result = Map<String, dynamic>.from(row);
      if (row['activitySource'] case [String origin, String turn]) {
        result['activitySource'] = [relocate(owner, origin), turn];
      }
      if (OxLocalCompaction.read(row, session: session, agent: owner)
          case final archive?) {
        result[OxLocalCompaction.key] = OxLocalCompaction.capture(
          sessionId: relocate(owner, session),
          agentId: owner,
          messages: [
            for (final original in archive.messages)
              Map<String, dynamic>.from(message(original, owner, session)),
          ],
          replaced: archive.replaced,
        ).toJson();
      }
      for (final key in [
        'firstCoreMemory',
        'firstRecallMemory',
        'harnessMemoryReceipt',
      ]) {
        if (row.containsKey(key)) result[key] = memory.receipt(row[key]);
      }
      if (row['toolChain'] case final List calls) {
        result['toolChain'] = [
          for (final call in calls)
            if (call is Map && call.containsKey('localMemorySources'))
              {
                ...call,
                'localMemorySources': memory.receipt(
                  call['localMemorySources'],
                  ownerKey: 'agent',
                ),
              }
            else
              call,
        ];
      }
      return result;
    }

    Map session(Map row) {
      final id = row['id'];
      final owner = owners[id];
      if (id is! String || owner == null) return row;
      final fork = row['replyFork'];
      return {
        ...row,
        'id': copies[id] ?? id,
        if (fork is Map && fork['agent'] == owner && fork['session'] is String)
          'replyFork': {
            ...fork,
            'session': relocate(owner, fork['session'] as String),
          },
      };
    }

    bool alreadyCopied(Object? id) =>
        copies.containsKey(id) && local.containsKey(copies[id]);
    final data = Map.of(incoming);
    data['chatSessions'] = [
      for (final row in rows)
        if (row is! Map) row else if (!alreadyCopied(row['id'])) session(row),
    ];
    data['chatMessages'] = {
      for (final entry in messages.entries)
        if (!alreadyCopied(entry.key))
          copies[entry.key] ?? entry.key: switch ((
            entry.value,
            owners[entry.key],
          )) {
            (final List originalRows, final String owner) => [
              for (final row in originalRows)
                if (row is Map)
                  message(row, owner, entry.key as String)
                else
                  row,
            ],
            _ => entry.value,
          },
    };
    for (final key in [
      'chatDrafts',
      'chatPendingAttachments',
      'chatQuoteDrafts',
    ]) {
      final original = incoming[key];
      if (original is! Map) continue;
      data[key] = {
        for (final entry in original.entries)
          if (!alreadyCopied(entry.key))
            copies[entry.key] ?? entry.key: switch (entry.value) {
              final Map quote
                  when key == 'chatQuoteDrafts' &&
                      quote['session'] == entry.key &&
                      owners[entry.key] == quote['agent'] =>
                {...quote, 'session': copies[entry.key] ?? entry.key},
              final value => value,
            },
      };
    }
    if (copies.containsKey(incoming['sessionId']) ||
        copies.containsKey(incoming['activeChatSessionId'])) {
      data
        ..remove('sessionId')
        ..remove('activeChatSessionId')
        ..remove('agentId');
    }
    if (relocatedMemory != null) data['memoryStore'] = relocatedMemory;
    if (incoming[OxWorkflowBackup.key] case final Map workflow) {
      data[OxWorkflowBackup.key] = {
        ...workflow,
        for (final key in ['rules', 'runs'])
          if (workflow[key] case final List items)
            key: [
              for (final item in items)
                if (item case {'agent': String owner, 'session': String id})
                  {...item, 'session': relocate(owner, id)}
                else
                  item,
            ],
      };
    }
    return OxBackupChatSources._(data, Map.unmodifiable(copies));
  }

  static String _copyId(String session, String owner, List messages) =>
      's_backup_${OxMemoryRecord.digestSourceMessage(jsonEncode([session, owner, messages]))}';

  static bool _messageConflict(
    String session,
    String owner,
    Object? local,
    List incoming,
  ) {
    if (local is! Map || local[session] is! List) return false;
    Iterable<Map> originals(List rows) sync* {
      for (final row in rows.whereType<Map>()) {
        final archive = OxLocalCompaction.read(
          row,
          session: session,
          agent: owner,
        );
        if (archive != null) {
          yield* archive.messages;
        } else {
          yield row;
        }
      }
    }

    final known = {
      for (final row in originals(local[session] as List)) row['id']: row,
    };
    return originals(incoming).any((row) {
      final saved = known[row['id']];
      if (row['id'] is! String || saved == null) return false;
      return !OxStateSecretCodec.deepEquals(
        [
          saved['isUser'],
          saved['text'],
          saved['rawMarkdown'] ?? '',
          saved['attachments'] ?? [],
        ],
        [
          row['isUser'],
          row['text'],
          row['rawMarkdown'] ?? '',
          row['attachments'] ?? [],
        ],
      );
    });
  }
}
