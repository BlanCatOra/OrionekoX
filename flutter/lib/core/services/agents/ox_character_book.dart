import 'dart:convert';

import 'package:material_ui/material_ui.dart' show StringCharacters;

import 'ox_prompt_block.dart';

const oxCharacterCardMaxJsonBytes = 4 * 1024 * 1024;

String _text(Object? value) => value is String ? value.trim() : '';
List<String> _keys(Object? value) => value is List
    ? value
          .whereType<String>()
          .map((key) => key.trim())
          .where((key) => key.isNotEmpty)
          .toSet()
          .toList()
    : const [];
int _integer(Object? value, int fallback) =>
    value is num && value.isFinite ? value.toInt() : fallback;
String _label(String text) =>
    text.characters.take(80).toString().replaceAll(RegExp(r'\s+'), ' ');

/// SillyTavern 原生 World Info 中的辅助词模式。
enum OxWorldInfoFilter {
  andAny('AND ANY', '至少命中一个'),
  notAll('NOT ALL', '至少有一个未命中'),
  notAny('NOT ANY', '全部未命中'),
  andAll('AND ALL', '全部命中');

  const OxWorldInfoFilter(this.code, this.description);
  final String code, description;

  static OxWorldInfoFilter? fromNative(Object? value) => switch (value) {
    null || 0 => andAny,
    1 => notAll,
    2 => notAny,
    3 => andAll,
    _ => null,
  };

  static String displayKey(String key) =>
      key.isEmpty ? '空字符串' : (key.trim().isEmpty ? '空白字符' : key.trim());
}

class OxCharacterBookEntry {
  OxCharacterBookEntry(
    this.index,
    Map row, {
    this.retainedReason,
    this.worldInfoFilter,
    this.standalone = false,
  }) : name = _text(row['name']),
       comment = _text(row['comment']),
       body = _text(row['content']),
       keys = _keys(row['keys']),
       secondaryKeys = worldInfoFilter == null
           ? _keys(row['secondary_keys'])
           : List<String>.unmodifiable(
               (row['secondary_keys'] as List).cast<String>(),
             ),
       enabled = row['enabled'] == true,
       constant = row['constant'] == true,
       selective = row['selective'] == true,
       caseSensitive = row['case_sensitive'] == true,
       usesRegex = row['use_regex'] == true,
       position = _text(row['position']),
       order = _integer(row['insertion_order'], 0),
       priority = _integer(row['priority'], 0);

  final int index, order, priority;
  final String? retainedReason;
  final OxWorldInfoFilter? worldInfoFilter;
  final bool standalone;
  final String name, comment, body, position;
  final List<String> keys, secondaryKeys;
  final bool enabled, constant, selective, caseSensitive, usesRegex;

  String get label => name.isEmpty ? comment : name;
  String get title => label.isEmpty ? '条目 ${index + 1}' : label;
  bool get afterCharacter => position == 'after_char';

  String? get inactiveReason {
    if (!enabled) return standalone ? '原书已停用' : '原卡已停用';
    if (retainedReason != null) return retainedReason;
    final retained = standalone ? '仅随书保存' : '仅随卡保存';
    if (usesRegex) return '正则条目，$retained';
    if (body.startsWith('@@')) return '带有 V3 装饰指令，$retained';
    if (!const {'', 'before_char', 'after_char'}.contains(position)) {
      return '未支持的插入位置，$retained';
    }
    if (body.isEmpty) return '正文为空';
    if (!constant && keys.isEmpty) return '缺少关键词';
    if (!constant && selective && secondaryKeys.isEmpty) return '缺少辅助关键词';
    return null;
  }
}

typedef OxCharacterBookHit = ({
  OxCharacterBookEntry entry,
  String text,
  String source,
});

class OxCharacterBookMatch {
  const OxCharacterBookMatch(this.hits, this.omitted);
  final List<OxCharacterBookHit> hits;
  final int omitted;
  List<String> get sources => [for (final hit in hits) hit.source];
}

class OxCharacterBook {
  OxCharacterBook._(this.name, this.scanDepth, this.tokenBudget, this.entries);
  final String name;
  final int scanDepth, tokenBudget;
  final List<OxCharacterBookEntry> entries;

  bool get canUse => entries.any((e) => e.inactiveReason == null);

  static OxCharacterBook? fromStored(String card) {
    if (card.isEmpty || card.length > oxCharacterCardMaxJsonBytes) return null;
    try {
      final saved = jsonDecode(card);
      final data = saved is Map ? (saved['data'] ?? saved) : null;
      return data is Map ? read(data['character_book']) : null;
    } on FormatException {
      return null;
    }
  }

  static OxCharacterBook? read(
    Object? data, {
    String fallbackName = '角色书',
    Map<int, String> retainedReasons = const {},
    Map<int, OxWorldInfoFilter> worldInfoFilters = const {},
    bool standalone = false,
  }) {
    if (data is! Map || data['entries'] is! List) return null;
    final rows = data['entries'] as List;
    return OxCharacterBook._(
      _text(data['name']).isEmpty ? fallbackName : _text(data['name']),
      _integer(data['scan_depth'], 2).clamp(0, 0x7fffffff),
      _integer(data['token_budget'], 2048).clamp(0, 0x7fffffff),
      [
        for (final (index, row) in rows.indexed)
          if (row is Map)
            OxCharacterBookEntry(
              index,
              row,
              retainedReason: retainedReasons[index],
              worldInfoFilter: worldInfoFilters[index],
              standalone: standalone,
            ),
      ],
    );
  }

  static Iterable<String> previewConversation(
    List<Map<String, dynamic>> history,
  ) sync* {
    for (final row in history.reversed) {
      if (row['role'] != 'user' && row['role'] != 'assistant') continue;
      final content = row['content'];
      if (content is String) {
        yield content;
      } else if (content is List) {
        yield content
            .whereType<Map>()
            .where((part) => part['type'] == 'text')
            .map((part) => part['text'])
            .whereType<String>()
            .join('\n');
      }
    }
  }

  /// 只匹配当前会话的公开正文；最新一条排在最前。
  OxCharacterBookMatch match(
    Iterable<String> recent,
    Map<String, String> variables, {
    Set<int> pausedEntries = const {},
    bool reserveConstantBudget = false,
  }) {
    final texts = recent.take(scanDepth).toList();
    final folded = texts.map((value) => value.toLowerCase()).toList();
    String? findKey(List<String> keys, bool sensitive, {bool present = true}) {
      for (final key in keys) {
        final word = key.trim();
        final pattern = sensitive ? word : word.toLowerCase();
        final matches =
            key.isNotEmpty &&
            (sensitive ? texts : folded).any((text) => text.contains(pattern));
        if (matches == present) return key;
      }
      return null;
    }

    String? secondaryReason(OxCharacterBookEntry entry) {
      final keys = entry.secondaryKeys;
      final mode = entry.worldInfoFilter;
      if (mode == null) {
        final hit = findKey(keys, entry.caseSensitive);
        return hit == null ? null : '辅助词「${_label(hit)}」';
      }
      final lookForMatch =
          mode == OxWorldInfoFilter.andAny || mode == OxWorldInfoFilter.notAny;
      final key = findKey(keys, entry.caseSensitive, present: lookForMatch);
      final detail = switch (mode) {
        OxWorldInfoFilter.andAny =>
          key == null
              ? null
              : '命中「${_label(OxWorldInfoFilter.displayKey(key))}」',
        OxWorldInfoFilter.andAll =>
          key == null ? '${keys.length} 个辅助词全部命中' : null,
        OxWorldInfoFilter.notAny =>
          key == null ? '${keys.length} 个辅助词全部未命中' : null,
        OxWorldInfoFilter.notAll =>
          key == null
              ? null
              : '未命中「${_label(OxWorldInfoFilter.displayKey(key))}」',
      };
      return detail == null ? null : '${mode.code} · $detail';
    }

    final hits = <OxCharacterBookHit>[];
    for (final entry in entries) {
      if (pausedEntries.contains(entry.index) || entry.inactiveReason != null) {
        continue;
      }
      String reason = '常驻';
      if (!entry.constant) {
        final key = findKey(entry.keys, entry.caseSensitive);
        if (key == null) continue;
        reason = '关键词「${_label(key)}」';
        if (entry.selective) {
          final detail = secondaryReason(entry);
          if (detail == null) continue;
          reason += '、$detail';
        }
      }
      final body = OxPromptBlock.expand(
        title: entry.title,
        source: entry.body,
        values: variables,
        syntax: OxPromptSyntax.roleCard,
      ).text;
      if (body.isEmpty) continue;
      final title = entry.label.isEmpty ? '' : ' · ${_label(entry.label)}';
      hits.add((
        entry: entry,
        text: body,
        source: '${_label(name)} · 条目 ${entry.index + 1}$title · $reason',
      ));
    }
    int byOrder(OxCharacterBookHit a, OxCharacterBookHit b) {
      final order = a.entry.order.compareTo(b.entry.order);
      return order == 0 ? a.entry.index.compareTo(b.entry.index) : order;
    }

    hits.sort((a, b) {
      if (reserveConstantBudget && a.entry.constant != b.entry.constant) {
        return a.entry.constant ? -1 : 1;
      }
      final priority = b.entry.priority.compareTo(a.entry.priority);
      return priority == 0 ? byOrder(a, b) : priority;
    });
    // 按完整条目保留高优先级文字，同时计入条目之间的换行。
    final total = hits.length;
    var tokens = 0;
    var accepted = 0;
    for (final hit in hits) {
      tokens +=
          OxPromptBlock.estimateTokens(hit.text) + (accepted == 0 ? 0 : 1);
      if (tokens > tokenBudget) break;
      accepted++;
    }
    hits.removeRange(accepted, total);
    hits.sort(byOrder);
    return OxCharacterBookMatch(hits, total - accepted);
  }
}
