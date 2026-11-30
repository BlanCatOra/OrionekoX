import 'ox_memory_record.dart';

/// 已删除记忆各版本的校验值，随正文快照及备份保存。
class OxDeletedMemoryLineages {
  const OxDeletedMemoryLineages.empty() : _byOwner = const {};
  OxDeletedMemoryLineages._(this._byOwner);

  static const key = 'deletedLineages';
  static final _digest = RegExp(r'^[a-f0-9]{64}$');
  final Map<String, Map<String, Set<String>>> _byOwner;

  factory OxDeletedMemoryLineages.fromJson(Object? raw) {
    if (raw == null) return const OxDeletedMemoryLineages.empty();
    const invalid = FormatException('已删除记忆的标识格式不完整。');
    if (raw is! Map) throw invalid;
    final byOwner = <String, Map<String, Set<String>>>{};
    for (final entry in raw.entries) {
      final owner = entry.key;
      final rows = entry.value;
      if (owner is! String || rows is! List) throw invalid;
      final ids = <String, Set<String>>{};
      for (final row in rows) {
        if (row case {'id': String id, 'fingerprints': List fingerprints}
            when id.isNotEmpty &&
                fingerprints.isNotEmpty &&
                fingerprints.every(
                  (hash) => hash is String && _digest.hasMatch(hash),
                )) {
          (ids[id] ??= {}).addAll(fingerprints.cast<String>());
        } else {
          throw invalid;
        }
      }
      if (ids.isNotEmpty) byOwner[owner] = ids;
    }
    return OxDeletedMemoryLineages._(byOwner);
  }

  bool get isEmpty => _byOwner.isEmpty;
  Iterable<String> get owners => _byOwner.keys;
  int get count => _byOwner.values.fold(0, (sum, ids) => sum + ids.length);

  bool containsId(String owner, String id) =>
      _byOwner[owner]?.containsKey(id) == true;

  Map<String, List<Map<String, Object>>> toJson() => {
    for (final owner in _byOwner.entries)
      owner.key: [
        for (final entry in owner.value.entries)
          {'id': entry.key, 'fingerprints': entry.value.toList()..sort()},
      ],
  };

  bool contains(OxMemoryRecord record, {bool includeHistory = false}) {
    final ids = _byOwner[record.agentId];
    if (ids == null) return false;
    bool hasVersion(OxMemoryVersion version) => record
        .lineageFingerprints(version)
        .any((anchor) => ids[anchor.id]?.contains(anchor.fingerprint) == true);
    return hasVersion(record.currentVersion) ||
        includeHistory && record.history.any(hasVersion);
  }

  OxDeletedMemoryLineages addRecords(Iterable<OxMemoryRecord> records) {
    final added = <String, Map<String, Set<String>>>{};
    for (final record in records) {
      final ids = added[record.agentId] ??= {};
      for (final version in [...record.history, record.currentVersion]) {
        for (final anchor in record.lineageFingerprints(version)) {
          (ids[anchor.id] ??= {}).add(anchor.fingerprint);
        }
      }
    }
    return merge(OxDeletedMemoryLineages._(added));
  }

  OxDeletedMemoryLineages merge(OxDeletedMemoryLineages other) {
    if (other.isEmpty) return this;
    final byOwner = Map.of(_byOwner);
    for (final entry in other._byOwner.entries) {
      final ids = Map.of(byOwner[entry.key] ?? const <String, Set<String>>{});
      for (final row in entry.value.entries) {
        ids[row.key] = {...?ids[row.key], ...row.value};
      }
      byOwner[entry.key] = ids;
    }
    return OxDeletedMemoryLineages._(byOwner);
  }
}
