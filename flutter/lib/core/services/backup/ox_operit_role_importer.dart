import 'dart:convert';

import 'package:orionekox/app/ox_provider_models.dart';
import 'package:orionekox/core/services/harness/harness_digest.dart';

class OxOperitRoleCard {
  const OxOperitRoleCard({
    required this.id,
    required this.name,
    required this.systemPrompt,
    this.promptModules = const <OxPromptModule>[],
  });

  final String id;
  final String name;
  final String systemPrompt;
  final List<OxPromptModule> promptModules;
}

class OxOperitRoleImport {
  const OxOperitRoleImport({required this.cards, required this.skipped});

  final List<OxOperitRoleCard> cards;
  final int skipped;
}

/// 将 Operit 角色卡中的资料与提示词转换为本地 Agent 设定。
class OxOperitRoleImporter {
  static const _cardPrefix = 'operit_card_';
  static const _tagPrefix = 'operit_tag_';

  static final _cardId = RegExp('^$_cardPrefix[a-f0-9]{64}\$');

  static bool isImportedCard(String id) => _cardId.hasMatch(id);
  static bool isImportedModule(String id) => id.startsWith(_tagPrefix) || id == 'operit_card_marks';

  static const _maxCards = 100;
  static const _maxImportedCharacters = 4 * 1024 * 1024;

  static OxOperitRoleImport parseDocuments(List<String> documents) {
    final sources =
        <({Iterable<Object?> cards, Map<String, Map<String, dynamic>> tags})>[];
    final libraryTags = <String, Map<String, dynamic>>{};
    for (final document in documents) {
      final Object? decoded;
      try {
        decoded = jsonDecode(
          document.startsWith('\uFEFF') ? document.substring(1) : document,
        );
      } on FormatException {
        throw const FormatException('角色卡文件包含无效的 JSON');
      }
      final library = _readLibraryRecords(decoded);
      if (library != null) {
        libraryTags.addAll(_readTags(library.where(_isPromptTag).toList()));
      }
      final entries = library?.where(_isNativeCard) ?? _readEntries(decoded);
      if (entries == null) {
        throw const FormatException('无法识别 Operit 角色卡格式');
      }
      sources.add((
        cards: entries,
        tags: _readTags(decoded is Map ? decoded['promptTags'] : null),
      ));
    }

    final cards = <String, OxOperitRoleCard>{};
    var skipped = 0;
    var importedCharacters = 0;
    for (final source in sources) {
      final tags = <String, Map<String, dynamic>>{
        ...libraryTags,
        ...source.tags,
      };
      for (final entry in source.cards) {
        final card = entry is Map<String, dynamic>
            ? _convert(entry, tags)
            : null;
        if (card == null || cards.containsKey(card.id)) {
          skipped++;
          continue;
        }
        if (cards.length == _maxCards) {
          throw const FormatException('一次最多导入 100 张角色卡');
        }
        importedCharacters += card.name.length + card.systemPrompt.length;
        for (final module in card.promptModules) {
          importedCharacters +=
              module.id.length +
              module.title.length +
              module.content.length +
              module.description.length +
              module.category.length;
        }
        if (importedCharacters > _maxImportedCharacters) {
          throw const FormatException('角色设定与模块内容超过导入上限，请分批导入');
        }
        cards[card.id] = card;
      }
    }
    return OxOperitRoleImport(
      cards: List<OxOperitRoleCard>.unmodifiable(cards.values),
      skipped: skipped,
    );
  }

  static List<Map<String, dynamic>>? _readLibraryRecords(Object? root) {
    if (root is! Map<String, dynamic>) return null;
    if (root.length == 1 &&
        root.containsKey('__operit_preferences_schema_version')) {
      return const <Map<String, dynamic>>[];
    }
    final records = <Map<String, dynamic>>[];
    for (final entry in root.entries) {
      final value = entry.value;
      if (!entry.key.startsWith('record_') || value is! Map<String, dynamic>) {
        continue;
      }
      if (!_isNativeCard(value) && !_isPromptTag(value)) continue;
      final id = value['id'];
      records.add(
        id is String && id.isNotEmpty
            ? value
            : <String, dynamic>{
                ...value,
                'id': entry.key.substring('record_'.length),
              },
      );
    }
    return records.isEmpty ? null : records;
  }

  static Iterable<Object?>? _readEntries(Object? root) {
    if (root is List && (root.isEmpty || root.any(_isNativeCard))) return root;
    if (root is! Map<String, dynamic>) return null;

    if (root.containsKey('characterCards')) {
      final cards = root['characterCards'];
      return cards is List ? cards : null;
    }
    if (root.containsKey('character_card_list')) {
      final ids = _readPreferenceIds(root['character_card_list']);
      return ids?.map((id) => _readPreferenceCard(root, id));
    }
    if (root['spec'] == 'chara_card_v2') {
      final data = root['data'];
      final extensions = data is Map ? data['extensions'] : null;
      final operit = extensions is Map ? extensions['operit'] : null;
      if (operit is Map && operit['schema'] == 'operit_character_card_v1') {
        final payload = operit['character_card'];
        if (payload is Map<String, dynamic>) return <Object?>[payload];
      }
    }
    return _isNativeCard(root) ? <Object?>[root] : null;
  }

  static bool _isNativeCard(Object? value) {
    return value is Map<String, dynamic> &&
        value['name'] is String &&
        (value.containsKey('characterSetting') ||
            value.containsKey('advancedCustomPrompt') ||
            value.containsKey('openingStatement'));
  }

  static bool _isPromptTag(Map<String, dynamic> value) =>
      value['name'] is String && value['promptContent'] is String;

  static List<Object?>? _readPreferenceIds(Object? value) {
    if (value is List) return value;
    if (value is! String) return null;
    try {
      final decoded = jsonDecode(value);
      return decoded is List ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  static Map<String, dynamic>? _readPreferenceCard(
    Map<String, dynamic> preferences,
    Object? id,
  ) {
    if (id is! String || id.isEmpty) return null;
    final prefix = 'character_card_${id}_';
    return <String, dynamic>{
      'id': id,
      'name': preferences['${prefix}name'],
      'description': preferences['${prefix}description'],
      'characterSetting': preferences['${prefix}character_setting'],
      'otherContentChat': preferences['${prefix}other_content_chat'],
      'otherContent': preferences['${prefix}other_content'],
      'otherContentVoice': preferences['${prefix}other_content_voice'],
      'attachedTagIds': preferences['${prefix}attached_tag_ids'],
      'advancedCustomPrompt': preferences['${prefix}advanced_custom_prompt'],
      'openingStatement': preferences['${prefix}opening_statement'],
      'marks': preferences['${prefix}marks'],
      'isDefault': preferences['${prefix}is_default'],
    };
  }

  static Map<String, Map<String, dynamic>> _readTags(Object? values) {
    if (values is! List) return const <String, Map<String, dynamic>>{};
    return <String, Map<String, dynamic>>{
      for (final tag in values.whereType<Map<String, dynamic>>())
        if (tag['id'] is String && (tag['id'] as String).isNotEmpty)
          tag['id'] as String: tag,
    };
  }

  static OxOperitRoleCard? _convert(
    Map<String, dynamic> card,
    Map<String, Map<String, dynamic>> exportedTags,
  ) {
    String read(String key) {
      final value = card[key];
      return value is String ? value.trim() : '';
    }

    final sourceId = read('id');
    final name = read('name');
    final isDefault = card['isDefault'];
    if (name.isEmpty ||
        sourceId == 'default_character' ||
        isDefault == true ||
        isDefault == 'true') {
      return null;
    }

    final description = read('description');
    final setting = read('characterSetting');
    final chat = read('otherContentChat');
    final chatStyle = chat.isEmpty ? read('otherContent') : chat;
    final voiceStyle = read('otherContentVoice');
    final advanced = read('advancedCustomPrompt');
    final opening = read('openingStatement');
    final marks = read('marks');
    final systemPrompt = <String>[
      if (description.isNotEmpty) description,
      if (setting.isNotEmpty) setting,
      if (chatStyle.isNotEmpty) '## 对话风格\n$chatStyle',
      if (voiceStyle.isNotEmpty) '## 语音风格\n$voiceStyle',
      if (advanced.isNotEmpty) '## 补充提示词\n$advanced',
      if (opening.isNotEmpty) '## 开场白示例\n$opening',
    ].join('\n\n');
    final identity = sourceId.isEmpty
        ? jsonEncode(<String>['content', name, systemPrompt])
        : jsonEncode(<String>['operit-id', sourceId]);
    return OxOperitRoleCard(
      id: '$_cardPrefix${OxHarnessDigest.sha256Hex(identity)}',
      name: name,
      systemPrompt: systemPrompt,
      promptModules: List<OxPromptModule>.unmodifiable(<OxPromptModule>[
        ..._promptModules(card, exportedTags),
        if (marks.isNotEmpty)
          OxPromptModule(
            id: 'operit_card_marks',
            title: '角色备注',
            category: '资料',
            content: marks,
            enabled: false,
          ),
      ]),
    );
  }

  /// 读取可独立加入现有 Agent 的标签，包括角色卡内嵌的标签。
  static List<OxPromptModule> parsePromptTags(String document) {
    if (document.length > _maxImportedCharacters ||
        utf8.encode(document).length > _maxImportedCharacters) {
      throw const FormatException('标签文件超过 4 MiB');
    }
    final Object? root;
    try {
      root = jsonDecode(
        document.startsWith('\uFEFF') ? document.substring(1) : document,
      );
    } on FormatException {
      throw const FormatException('标签文件包含无效的 JSON');
    }
    final modules = <String, OxPromptModule>{};
    void collect(Object? values) {
      if (values is! Iterable) return;
      for (final value in values.whereType<Map<String, dynamic>>()) {
        final id = value['id'];
        if (id is! String || id.trim().isEmpty) continue;
        final tag = _tagModule(id, value);
        if (tag == null) continue;
        final old = modules[tag.id];
        if (old != null &&
            (old.title != tag.title ||
                old.content != tag.content ||
                old.description != tag.description ||
                old.category != tag.category)) {
          throw FormatException('标签「${tag.title}」有多个版本，请选择单独的标签库');
        }
        modules[tag.id] = tag;
      }
    }

    final records = _readLibraryRecords(root);
    collect(records);
    if (root is Map) collect(root['promptTags']);
    final ordered = <String>{};
    for (final card
        in (records ?? _readEntries(root) ?? const []).whereType<Map>()) {
      collect(card['attachedTags']);
      final bindings = _readPreferenceIds(card['attachedTagIds']);
      final ids = bindings != null && bindings.isNotEmpty
          ? bindings.whereType<String>()
          : _readTags(card['attachedTags']).keys;
      for (final id in ids) {
        ordered.add('$_tagPrefix$id');
      }
    }
    if (modules.isEmpty) throw const FormatException('文件中没有带正文的 Operit 标签');
    ordered.addAll(modules.keys);
    return [for (final id in ordered) ?modules[id]];
  }

  static OxPromptModule? _tagModule(String id, Map<String, dynamic>? tag) {
    final title = tag?['name'], content = tag?['promptContent'];
    if (title is! String ||
        title.trim().isEmpty ||
        content is! String ||
        content.trim().isEmpty) {
      return null;
    }
    final description = tag?['description'], category = tag?['tagType'];
    return OxPromptModule(
      id: '$_tagPrefix$id',
      title: title,
      content: content,
      category: category is String && category.isNotEmpty ? category : '自定义',
      description: description is String ? description : '',
    );
  }

  static List<OxPromptModule> _promptModules(
    Map<String, dynamic> card,
    Map<String, Map<String, dynamic>> exportedTags,
  ) {
    final embedded = _readTags(card['attachedTags']);
    final attached = _readPreferenceIds(card['attachedTagIds'])
        ?.whereType<String>()
        .toSet();
    final ids = attached != null && attached.isNotEmpty
        ? attached
        : embedded.keys;
    final modules = <OxPromptModule>[];
    for (final id in ids) {
      final tag = embedded[id] ?? exportedTags[id];
      final module = _tagModule(id, tag);
      if (module != null) modules.add(module);
    }
    return modules;
  }
}
