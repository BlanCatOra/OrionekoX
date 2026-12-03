import 'dart:convert';

import 'package:crypto/crypto.dart';

/// 一条终端会话历史记录。
class OxTerminalHistoryEntry {
  const OxTerminalHistoryEntry({
    required this.id,
    required this.command,
    required this.output,
    required this.exitCode,
    required this.at,
    this.sessionId = '',
    this.screenTitle,
    this.outputTruncated,
  });

  static const int outputByteLimit = 24000;

  /// 稳定标识。
  final String id;

  /// 执行的命令。
  final String command;

  /// 捕获到的输出。
  final String output;

  /// 仅记录实际裁剪结果。旧记录和未提供该状态的来源为 null。
  final bool? outputTruncated;

  /// 退出码；未完成时为 -1。
  final int exitCode;

  /// 结束时间，展示用。
  final String at;

  /// 来源会话标识。
  final String sessionId;

  /// 用户保存终端视口时的会话名称；命令回放记录无此字段。
  final String? screenTitle;

  bool get isScreen => screenTitle != null;
  bool get isSession =>
      isScreen && sessionId.isNotEmpty && id == 'session_$sessionId';

  /// 是否成功。
  bool get ok => exitCode == 0;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        if (isScreen) 'kind': 'screen',
        if (isScreen) 'title': screenTitle,
        if (!isScreen) 'command': command,
        'output': output,
        if (outputTruncated != null) 'outputTruncated': outputTruncated,
        if (exitCode != -1 || !isScreen) 'exitCode': exitCode,
        'at': at,
        'sessionId': sessionId,
      };

  static OxTerminalHistoryEntry fromJson(Map<String, dynamic> json) {
    return OxTerminalHistoryEntry(
      id: json['id']?.toString() ?? '',
      command: json['command']?.toString() ?? '',
      screenTitle: json['kind'] == 'screen' ? json['title']?.toString() ?? '终端' : null,
      output: json['output']?.toString() ?? '',
      outputTruncated: json['outputTruncated'] is bool
          ? json['outputTruncated'] as bool
          : null,
      exitCode: (json['exitCode'] as num?)?.toInt() ?? -1,
      at: json['at']?.toString() ?? '',
      sessionId: json['sessionId']?.toString() ?? '',
    );
  }
}

typedef _RemovedSessionSnapshot = ({
  String outputHash,
  int exitCode,
  String at,
});

/// 终端历史存储：保留已关闭会话的命令与输出，供回放。
///
/// 只保留最近 [maxEntries] 条，避免无限增长。
class OxTerminalHistoryStore {
  OxTerminalHistoryStore({this.maxEntries = defaultMaxEntries});

  static const defaultMaxEntries = 100;

  static ({List<Map<String, dynamic>> entries, int overflow, int imported}) mergeBackupEntries(
    Object? local,
    List incoming,
  ) {
    final records = <String, ({Map<String, dynamic> row, int? time, bool exited, bool imported})>{};
    int compareTime(int? a, int? b) {
      if (a == null) return b == null ? 0 : -1;
      return b == null ? 1 : a.compareTo(b);
    }

    for (final source in [if (local is List) local, incoming]) {
      for (final row in source.whereType<Map<String, dynamic>>()) {
        final id = row['id']?.toString() ?? '';
        if (id.isEmpty) continue;
        final time = DateTime.tryParse(row['at']?.toString() ?? '')?.microsecondsSinceEpoch;
        final code = row['exitCode'];
        if (code != null && code is! num) continue;
        final exited = code is num && code >= 0;
        final prior = records[id];
        if (prior != null && (prior.exited && !exited ||
            prior.exited == exited && compareTime(time, prior.time) < 0)) {
          continue;
        }
        records[id] = (row: row, time: time, exited: exited, imported: identical(source, incoming));
      }
    }

    final newest = records.entries.toList()..sort((a, b) {
      final byTime = compareTime(b.value.time, a.value.time);
      return byTime != 0 ? byTime : a.key.compareTo(b.key);
    });
    final retained = newest.take(defaultMaxEntries);
    return (
      entries: retained.map((e) => e.value.row).toList(),
      overflow: newest.length > defaultMaxEntries ? newest.length - defaultMaxEntries : 0,
      imported: retained.where((e) => e.value.imported).length,
    );
  }

  /// 最多保留的条目数。
  final int maxEntries;

  final List<OxTerminalHistoryEntry> _entries = <OxTerminalHistoryEntry>[];
  final _removedSessions = <String, _RemovedSessionSnapshot>{};
  static final _hashPattern = RegExp(r'^[a-f0-9]{64}$');

  /// 全部记录，最新的在前。
  List<OxTerminalHistoryEntry> get entries =>
      List<OxTerminalHistoryEntry>.unmodifiable(_entries);

  /// 追加一条记录。超出上限时丢弃最旧的。
  void add(OxTerminalHistoryEntry entry) {
    if (!_hasContent(entry)) return;
    _removedSessions.remove(entry.id);
    _insert(entry);
  }

  void _insert(OxTerminalHistoryEntry entry) {
    _entries.removeWhere((item) => item.id == entry.id);
    _entries.insert(0, entry);
    if (_entries.length > maxEntries) {
      _entries.removeRange(maxEntries, _entries.length);
    }
  }

  bool _hasContent(OxTerminalHistoryEntry entry) =>
      entry.id.isNotEmpty &&
      (entry.isScreen ? entry.output : entry.command).trim().isNotEmpty;

  OxTerminalHistoryEntry? _entryFor(String id) =>
      _entries.where((entry) => entry.id == id).firstOrNull;

  _RemovedSessionSnapshot _snapshotOf(OxTerminalHistoryEntry entry) => (
    outputHash: sha256.convert(utf8.encode(entry.output)).toString(),
    exitCode: entry.exitCode,
    at: entry.at,
  );

  /// 活动会话只有正文变化或真实退出后才重新归档。
  bool shouldRemember(OxTerminalHistoryEntry entry) {
    if (!_hasContent(entry)) return false;
    final removed = entry.isSession ? _removedSessions[entry.id] : null;
    if (removed != null) {
      if (removed.exitCode >= 0) return false;
      if (entry.exitCode < 0 &&
          (entry.at.compareTo(removed.at) < 0 ||
              _snapshotOf(entry).outputHash == removed.outputHash)) {
        return false;
      }
    }
    final prior = _entryFor(entry.id);
    if (prior == null) return true;
    final wasExited = prior.exitCode >= 0;
    final hasExited = entry.exitCode >= 0;
    if ((wasExited && !hasExited) ||
        (wasExited == hasExited && prior.at.compareTo(entry.at) > 0)) {
      return false;
    }
    return prior.screenTitle != entry.screenTitle ||
        prior.output != entry.output ||
        prior.exitCode != entry.exitCode ||
        (entry.outputTruncated != null &&
            prior.outputTruncated != entry.outputTruncated);
  }

  void remember(OxTerminalHistoryEntry entry) {
    if (!shouldRemember(entry)) return;
    if (entry.exitCode >= 0) _removedSessions.remove(entry.id);
    _insert(entry);
  }

  /// 按标识删除。
  OxTerminalHistoryEntry? remove(String id) {
    final removed = _entryFor(id);
    if (removed == null) return null;
    if (removed.isSession) {
      _removedSessions.remove(id);
      _removedSessions[id] = _snapshotOf(removed);
      _trimExitedRemovals();
    }
    _entries.removeWhere((e) => e.id == id);
    return removed;
  }

  /// 撤销当前删除，保留这期间产生的更新记录。
  void restoreRemoved(OxTerminalHistoryEntry entry) {
    if (_entryFor(entry.id) != null) return;
    final removed = entry.isSession ? _removedSessions[entry.id] : null;
    if (removed != null && removed != _snapshotOf(entry)) return;
    add(entry);
  }

  void _trimExitedRemovals() {
    final exited = _removedSessions.entries
        .where((item) => item.value.exitCode >= 0)
        .map((item) => item.key)
        .toList();
    final overflow = exited.length - maxEntries;
    if (overflow <= 0) return;
    for (final id in exited.take(overflow)) {
      _removedSessions.remove(id);
    }
  }

  /// 清空。
  void clear() {
    _entries.clear();
    _removedSessions.clear();
  }

  /// 序列化。
  Map<String, dynamic> toJson() => <String, dynamic>{
        'entries': _entries.map((e) => e.toJson()).toList(),
        if (_removedSessions.isNotEmpty)
          'removedSessions': {
            for (final item in _removedSessions.entries)
              item.key: {
                'outputHash': item.value.outputHash,
                'exitCode': item.value.exitCode,
                'at': item.value.at,
              },
          },
      };

  /// 恢复。损坏条目跳过。
  void restore(Map<String, dynamic> json) {
    clear();
    final removed = json['removedSessions'];
    if (removed is Map) {
      for (final item in removed.entries) {
        if (item.key case final String id when id.startsWith('session_')) {
          if (item.value case {
            'outputHash': final String hash,
            'exitCode': final int exitCode,
            'at': final String at,
          } when _hashPattern.hasMatch(hash)) {
            _removedSessions[id] = (outputHash: hash, exitCode: exitCode, at: at);
          }
        }
      }
      _trimExitedRemovals();
    }
    final raw = json['entries'];
    if (raw is! List) return;
    for (final item in raw) {
      if (item is! Map) continue;
      try {
        final entry = OxTerminalHistoryEntry.fromJson(
          Map<String, dynamic>.from(item),
        );
        if (entry.id.isNotEmpty) _entries.add(entry);
      } catch (_) {
        // 单条损坏不影响其他记录。
      }
    }
    if (_entries.length > maxEntries) {
      _entries.removeRange(maxEntries, _entries.length);
    }
  }
}
