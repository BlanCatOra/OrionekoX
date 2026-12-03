import 'dart:convert';

import 'package:orionekox/core/services/attachments/ox_workspace_documents.dart';

import 'ox_character_book.dart';

/// 一份独立 JSON 的原文及显示名。运行时只读取支持的词条字段。
class OxStandaloneBookSource {
  OxStandaloneBookSource._(this.fileName, this.text, this.bom);
  final String fileName, text;
  final bool bom;
  static const int maxBytes = oxCharacterCardMaxJsonBytes;

  late final _result = _decode();
  OxCharacterBook? get book => _result.book;
  String get format => _result.format;

  static OxStandaloneBookSource read(
    String name,
    String text, {
    bool bom = false,
  }) {
    final source = OxStandaloneBookSource._(
      OxWorkspaceDocuments.filename(name),
      text,
      bom,
    );
    if (source._result.error case final error?) throw FormatException(error);
    return source;
  }

  // 限制条件在卡内无法复现时，防止词条无条件触发。
  static bool _disableInCard(OxCharacterBookEntry entry) =>
      entry.enabled &&
      (entry.retainedReason != null ||
          (entry.worldInfoFilter != null &&
              entry.worldInfoFilter != OxWorldInfoFilter.andAny));

  late final int disabledOnExport =
      book?.entries.where(_disableInCard).length ?? 0;

  /// 提供角色卡使用的条目列表。独立文件的原文、包装和 BOM 保留在 source。
  Map<String, dynamic> forCard() {
    final portable = <String, dynamic>{};
    final result = _decode(export: portable);
    if (result.error case final error?) throw FormatException(error);
    return portable;
  }

  ({OxCharacterBook? book, String format, String? error}) _decode({
    Map<String, dynamic>? export,
  }) {
    try {
      if (text.length > maxBytes ||
          utf8.encode(text).length + (bom ? 3 : 0) > maxBytes) {
        throw const FormatException('独立角色书不能超过 4 MiB');
      }
      final root = jsonDecode(text);
      if (root is! Map) throw const FormatException('请选择独立角色书 JSON');
      final raw = switch (root['spec']) {
        'lorebook_v3' => root['data'],
        null => root,
        _ => throw const FormatException('这里需要独立角色书。整张角色卡可从“新建 Agent”导入。'),
      };
      if (raw is! Map) throw const FormatException('独立角色书缺少 data');
      final entries = raw['entries'];
      final worldInfo = entries is Map && root['spec'] == null;
      if (!worldInfo && entries is! List) {
        throw const FormatException('独立角色书缺少有效的 entries');
      }
      final normalized = <Map>[];
      final retained = <int, String>{};
      final modes = <int, OxWorldInfoFilter>{};
      void add(Object? input, {bool native = false}) {
        final n = normalized.length;
        final keysField = native ? 'key' : 'keys';
        if (input is! Map ||
            input['content'] is! String ||
            !_stringList(input[keysField]) ||
            (!native && input['enabled'] is! bool)) {
          throw FormatException('第 ${n + 1} 条的正文、关键词或启用状态格式有误');
        }
        if (native) {
          final r = _worldInfoEntry(input, native: true);
          normalized.add(export == null ? r.fields : {...input, ...r.fields});
          if (r.reason case final reason?) retained[n] = reason;
          if (r.mode case final mode?) modes[n] = mode;
        } else {
          final secondary = input['secondary_keys'];
          if (secondary != null && !_stringList(secondary)) {
            throw FormatException('第 ${n + 1} 条的辅助关键词格式有误');
          }
          for (final option in const [
            'constant',
            'selective',
            'use_regex',
            'case_sensitive',
          ]) {
            if (input[option] != null && input[option] is! bool) {
              throw FormatException('第 ${n + 1} 条的匹配选项格式有误');
            }
          }
          if (input['position'] != null && input['position'] is! String) {
            throw FormatException('第 ${n + 1} 条的插入位置格式有误');
          }
          final extensions = input['extensions'];
          if (extensions is Map && extensions.isNotEmpty) {
            // SillyTavern 将额外的触发条件和插入位置写在 Character Book 的词条扩展中。
            final options = {
              for (final item in extensions.entries)
                if (item.key is String)
                  (item.key as String).replaceAllMapped(
                    _snakePart,
                    (m) => m[1]!.toUpperCase(),
                  ): item.value,
            };
            final rules = _worldInfoEntry({
              ...options,
              'key': input['keys'],
              'keysecondary': secondary ?? const [],
              'selective': input['selective'] ?? false,
              'constant': input['constant'] ?? false,
            });
            if (rules.reason case final reason?) retained[n] = reason;
            normalized.add({
              ...input,
              if (options['position'] != null)
                'position': rules.fields['position'],
              if (options['caseSensitive'] != null)
                'case_sensitive': rules.fields['case_sensitive'],
            });
          } else {
            normalized.add(input);
          }
        }
      }

      if (worldInfo) {
        final ordered = <int, Object?>{};
        for (final item in entries.entries) {
          final uid = int.tryParse(item.key.toString());
          if (uid == null || uid < 0 || ordered.containsKey(uid)) {
            throw const FormatException('World Info 的词条编号格式有误');
          }
          ordered[uid] = item.value;
        }
        for (final uid in ordered.keys.toList()..sort()) {
          add(ordered[uid], native: true);
        }
      } else {
        for (final row in entries as List) {
          add(row);
        }
      }
      final name = fileName
          .replaceFirst(RegExp(r'\.json$', caseSensitive: false), '')
          .trim();
      final book = OxCharacterBook.read(
        {
          if (!worldInfo) ...raw,
          'entries': normalized,
          if (worldInfo && root['name'] is String) 'name': root['name'],
        },
        fallbackName: name.isEmpty ? '角色书' : name,
        retainedReasons: retained,
        worldInfoFilters: modes,
        standalone: true,
      )!;
      if (export != null) {
        export.addAll(Map<String, dynamic>.from(raw));
        export.putIfAbsent('name', () => book.name);
        export['entries'] = [
          for (final entry in book.entries)
            {
              ...normalized[entry.index],
              if (_disableInCard(entry)) 'enabled': false,
            },
        ];
      }
      return (
        book: book,
        format: worldInfo ? 'SillyTavern World Info' : 'Character Book',
        error: null,
      );
    } on FormatException catch (e) {
      return (
        book: null,
        format: '',
        error: e.source == null ? e.message : '角色书 JSON 无法解析',
      );
    }
  }

  bool sameFile(OxStandaloneBookSource other) =>
      identical(this, other) || (text == other.text && bom == other.bom);
}

final _snakePart = RegExp(r'_([a-z])');
final _worldRegexKey = RegExp(r'^/[\s\S]+/[gimsuy]*$');

bool _stringList(Object? value) =>
    value is List && value.every((key) => key is String);

({Map fields, String? reason, OxWorldInfoFilter? mode}) _worldInfoEntry(
  Map row, {
  bool native = false,
}) {
  final secondary = row['keysecondary'] ?? const [];
  final position = row['position'] ?? 0;
  final needsKeys = !native || row['constant'] != true;
  final hasSecondary =
      needsKeys &&
      row['selective'] != false &&
      secondary is List &&
      secondary.isNotEmpty;
  final filter = OxWorldInfoFilter.fromNative(row['selectiveLogic']);
  final keys = (row['key'] as List).cast<String>();
  final sourceFilter = row['characterFilter'];
  bool set(Object? value) =>
      value != null &&
      value != false &&
      value != 0 &&
      value != '' &&
      !(value is Iterable && value.isEmpty) &&
      !(value is Map && value.isEmpty);
  var unsupported = false;
  for (final key in const [
    'disable',
    'constant',
    'selective',
    'caseSensitive',
    'useProbability',
  ]) {
    if (row[key] != null && row[key] is! bool) unsupported = true;
  }
  for (final key in const [
    'vectorized',
    'ignoreBudget',
    'group',
    'sticky',
    'cooldown',
    'delay',
    'delayUntilRecursion',
    'triggers',
    'matchWholeWords',
    'automationId',
    'matchPersonaDescription',
    'matchCharacterDescription',
    'matchCharacterPersonality',
    'matchCharacterDepthPrompt',
    'matchScenario',
    'matchCreatorNotes',
    'characterFilterNames',
    'characterFilterTags',
  ]) {
    if (set(row[key])) unsupported = true;
  }
  if (row['scanDepth'] != null ||
      (row['useProbability'] != false &&
          row['probability'] != null &&
          row['probability'] != 100) ||
      (sourceFilter is Map
          ? set(sourceFilter['names']) || set(sourceFilter['tags'])
          : set(sourceFilter)) ||
      !_stringList(secondary)) {
    unsupported = true;
  }
  final words = <String>[
    if (needsKeys) ...keys,
    if (hasSecondary) ...secondary.whereType<String>(),
  ];
  final regex = words.any(_worldRegexKey.hasMatch);
  final reason = unsupported
      ? '带有未支持的 World Info 条件，仅随书保存'
      : hasSecondary &&
            (filter == null || (!native && filter != OxWorldInfoFilter.andAny))
      ? '辅助关键词模式未支持，仅随书保存'
      : words.any((s) => s.contains('{{'))
      ? '关键词含有模板，仅随书保存'
      : null;
  return (
    fields: {
      'keys': keys,
      'content': row['content'],
      'comment': row['comment'],
      'enabled': row['disable'] != true,
      'constant': row['constant'] == true,
      'selective': hasSecondary,
      'secondary_keys': secondary,
      'case_sensitive': row['caseSensitive'] == true,
      'use_regex': regex,
      'position': switch (position) {
        0 => 'before_char',
        1 => 'after_char',
        _ => 'world_info_$position',
      },
      'insertion_order': row['order'] ?? 100,
      'priority': row['order'] ?? 100,
    },
    reason: reason,
    mode: native && hasSecondary && _stringList(secondary) ? filter : null,
  );
}

class OxAgentBookAttachment {
  const OxAgentBookAttachment(
    this.source, {
    required this.enabled,
    this.paused = const {},
  });
  final OxStandaloneBookSource source;
  final bool enabled;
  final Set<int> paused;

  OxAgentBookAttachment copyWith({bool? enabled, Set<int>? paused}) =>
      OxAgentBookAttachment(
        source,
        enabled: enabled ?? this.enabled,
        paused: paused ?? this.paused,
      );

  Map<String, Object> toJson() => {
    'name': source.fileName,
    'text': source.text,
    if (source.bom) 'bom': true,
    'enabled': enabled,
    if (paused.isNotEmpty) 'paused': (paused.toList()..sort()),
  };

  static OxAgentBookAttachment? restore(Object? raw) {
    if (raw is! Map || raw['name'] is! String || raw['text'] is! String) {
      return null;
    }
    try {
      final name = OxWorkspaceDocuments.filename(raw['name'] as String);
      final text = raw['text'] as String;
      final paused = raw['paused'];
      return OxAgentBookAttachment(
        OxStandaloneBookSource._(name, text, raw['bom'] == true),
        enabled: raw['enabled'] == true,
        paused: paused is List
            ? Set.unmodifiable(paused.whereType<int>().where((i) => i >= 0))
            : const {},
      );
    } on FormatException {
      return null;
    }
  }
}
