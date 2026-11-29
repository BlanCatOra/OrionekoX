import '../memory/ox_core_memory_receipt.dart';
import '../memory/ox_memory_record.dart';

typedef OxMemoryToolRef = ({String id, String layer});

/// 本机记忆工具回执保存原文标识、版本和校验值。
class OxMemoryToolSources {
  OxMemoryToolSources._(
    this.agent,
    Map<OxMemoryToolRef, OxCoreMemorySource?> sources,
  ) : records = List.unmodifiable(sources.keys),
      _sources = Map.unmodifiable(sources);

  factory OxMemoryToolSources.versioned(
    String agent,
    Iterable<OxCoreMemorySource> sources,
  ) => OxMemoryToolSources._(agent, {
    for (final source in sources)
      (id: source.id, layer: source.layer.key): source,
  });

  final String agent;
  final List<OxMemoryToolRef> records;
  final Map<OxMemoryToolRef, OxCoreMemorySource?> _sources;

  OxCoreMemorySource? versionOf(OxMemoryToolRef ref) => _sources[ref];

  OxMemoryVersion? versionIn(OxMemoryToolRef ref, OxMemoryRecord record) =>
      record.agentId == agent ? _sources[ref]?.versionWithSourceIn(record) : null;

  Map<String, dynamic> toJson() => {
    'agent': agent,
    'records': [
      for (final ref in records)
        _sources[ref]?.toJson() ?? {'id': ref.id, 'layer': ref.layer},
    ],
  };

  static OxMemoryToolSources? restore(Object? value) {
    if (value case {'agent': final String agent, 'records': final List records}
        when agent.isNotEmpty && records.isNotEmpty && records.length <= 50) {
      final refs = <OxMemoryToolRef, OxCoreMemorySource?>{};
      for (final row in records) {
        if (row case {'id': final String id, 'layer': final String layer}
            when id.isNotEmpty &&
                OxMemoryLayer.values.any((item) => item.key == layer)) {
          final ref = (id: id, layer: layer);
          if (!row.containsKey('version') &&
              !row.containsKey('sha256') &&
              !row.containsKey('sourceSha256')) {
            if (refs[ref] != null) return null;
            refs[ref] = null;
          } else if (row
              case {
                'version': int version,
                'sha256': String digest,
                'sourceSha256': String sourceDigest,
              }
              when version > 0 &&
                  OxCoreMemorySource.isFingerprint(digest) &&
                  OxCoreMemorySource.isFingerprint(sourceDigest) &&
                  !refs.containsKey(ref)) {
            refs[ref] = OxCoreMemorySource(
              id,
              version,
              digest,
              layer: OxMemoryLayer.fromKey(layer),
              sourceDigest: sourceDigest,
            );
          } else {
            return null;
          }
        } else {
          return null;
        }
      }
      return OxMemoryToolSources._(agent, refs);
    }
    return null;
  }
}
