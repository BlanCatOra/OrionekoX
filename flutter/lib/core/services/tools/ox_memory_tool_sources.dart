import '../memory/ox_memory_record.dart';

typedef OxMemoryToolRef = ({String id, String layer});

/// 本机记忆工具回执中用于打开原文的引用。
class OxMemoryToolSources {
  OxMemoryToolSources(this.agent, Iterable<OxMemoryToolRef> records)
    : records = List.unmodifiable(records.toSet());

  final String agent;
  final List<OxMemoryToolRef> records;

  Map<String, dynamic> toJson() => {
    'agent': agent,
    'records': [
      for (final ref in records) {'id': ref.id, 'layer': ref.layer},
    ],
  };

  static OxMemoryToolSources? restore(Object? value) {
    if (value case {'agent': final String agent, 'records': final List records}
        when agent.isNotEmpty && records.isNotEmpty && records.length <= 50) {
      final refs = <OxMemoryToolRef>[];
      for (final row in records) {
        if (row case {'id': final String id, 'layer': final String layer}
            when id.isNotEmpty &&
                OxMemoryLayer.values.any((item) => item.key == layer)) {
          refs.add((id: id, layer: layer));
        } else {
          return null;
        }
      }
      return OxMemoryToolSources(agent, refs);
    }
    return null;
  }
}

typedef OxLocalToolOutput = ({String text, OxMemoryToolSources? memorySources});
