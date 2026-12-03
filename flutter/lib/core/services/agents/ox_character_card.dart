import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:orionekox/app/ox_providers.dart';

import 'ox_character_book.dart';

/// 卡片只携带角色文本和声明式资料。每次导入均由本机创建独立的 Agent。
class OxCharacterCard {
  OxCharacterCard._(this._data, this.sourceId, {this.v3 = false});

  static const maxJsonBytes = oxCharacterCardMaxJsonBytes;
  static const _maxField = 32 * 1024;
  static const fields = <String, String>{
    'name': '名称',
    'description': '角色描述',
    'personality': '性格',
    'scenario': '场景',
    'first_mes': '开场白',
    'system_prompt': '系统提示词',
    'post_history_instructions': '历史后指令',
    'mes_example': '对话示例',
  };
  static const _sections = <String, String>{
    'description': 'Description',
    'personality': 'Personality',
    'scenario': 'Scenario',
    'system_prompt': 'System prompt',
    'post_history_instructions': 'Post-history instructions',
    'mes_example': 'Example dialogue',
    'first_mes': '开场白示例',
  };
  static const _oldNames = {
    'name': 'char_name',
    'description': 'char_persona',
    'scenario': 'world_scenario',
    'first_mes': 'char_greeting',
    'mes_example': 'example_dialogue',
  };

  final Map<String, dynamic> _data;
  final String sourceId;
  final bool v3;
  String field(String key) => _data[key] is String ? _data[key] as String : '';
  List<String> get tags => List<String>.from(_data['tags'] as List);
  late final OxCharacterBook? book = OxCharacterBook.read(
    _data['character_book'],
  );
  String get author => field('creator');
  List<String> get alternateGreetings =>
      _openings(null, _data['alternate_greetings']);
  List<String> get extraSummary => [
    if (_data['character_book'] != null && book == null) '随卡保留角色书',
    if ((_data['extensions'] as Map).isNotEmpty) '随卡保留扩展资料',
  ];
  String get localPrompt => [
    for (final e in _sections.entries)
      if (e.key != 'first_mes' && field(e.key).trim().isNotEmpty)
        '## ${e.value}\n${field(e.key)}',
  ].join('\n\n');
  String get sourceJson {
    final text = jsonEncode({'version': v3 ? 3 : 2, 'data': _data});
    if (utf8.encode(text).length > maxJsonBytes) {
      throw const FormatException('角色卡资料超过 4 MB');
    }
    return text;
  }

  static OxCharacterCard read(Uint8List bytes) {
    if (bytes.length > maxJsonBytes) {
      throw const FormatException('角色卡 JSON 超过 4 MB');
    }
    final raw = jsonDecode(utf8.decode(bytes));
    if (raw is! Map<String, dynamic>) {
      throw const FormatException('请选择角色卡 JSON 或 PNG');
    }
    final spec = raw['spec'];
    final Map<String, dynamic> source;
    if (spec == 'chara_card_v2' || spec == 'chara_card_v3') {
      final data = raw['data'];
      if (data is! Map<String, dynamic>) {
        throw const FormatException('角色卡缺少 data');
      }
      source = data;
    } else if (spec == null &&
        (raw['name'] is String || raw['char_name'] is String) &&
        [
          ...fields.keys.where((k) => k != 'name'),
          ..._oldNames.values.where((k) => k != 'char_name'),
        ].any(raw.containsKey)) {
      source = raw;
    } else {
      throw const FormatException('无法识别角色卡格式');
    }
    final data = _portable(source);
    if ((data['name'] as String).trim().isEmpty) {
      throw const FormatException('角色卡缺少名称');
    }
    final digest = sha256.convert(utf8.encode(jsonEncode(_canonical(data))));
    return OxCharacterCard._(data, 'card_$digest', v3: spec == 'chara_card_v3');
  }

  OxCharacterCard edited(Map<String, String> edits) {
    final data = _portable({
      ..._data,
      for (final e in edits.entries)
        if (fields.containsKey(e.key)) e.key: e.value,
    });
    if ((data['name'] as String).trim().isEmpty) {
      throw const FormatException('请填写角色名称');
    }
    return OxCharacterCard._(data, sourceId, v3: v3);
  }

  static Map<String, dynamic> _portable(Map<String, dynamic> source) {
    String text(String key, [String fallback = '']) {
      final value = source[key] ?? source[_oldNames[key]] ?? fallback;
      if (value is! String ||
          value.length > _maxField ||
          (key == 'name' && value.characters.length > 256)) {
        throw FormatException('${fields[key] ?? key} 的格式或长度有误');
      }
      return value;
    }

    List<String> strings(String key) {
      final values = source[key] ?? const [];
      if (values is! List ||
          values.length > 512 ||
          !values.every((v) => v is String && v.length <= _maxField)) {
        throw FormatException('$key 需要是字符串列表');
      }
      return List<String>.from(values);
    }

    final book = source['character_book'];
    final extensions = source['extensions'];
    if (book != null && book is! Map ||
        extensions != null && extensions is! Map) {
      throw const FormatException('角色书或扩展格式有误');
    }
    final assets = source['assets'];
    if (assets != null &&
        (assets is! List ||
            !assets.every(
              (item) =>
                  item is Map &&
                  item['type'] == 'icon' &&
                  item['uri'] == 'ccdefault:',
            ))) {
      throw const FormatException('这张卡包含额外的图像或媒体资源，请导出仅含封面的角色卡');
    }
    return <String, dynamic>{
      if (assets != null) 'assets': _metadata(assets, 0),
      if (source.containsKey('nickname')) 'nickname': text('nickname'),
      if (source.containsKey('group_only_greetings'))
        'group_only_greetings': strings('group_only_greetings'),
      if (source['creator_notes_multilingual'] is Map)
        'creator_notes_multilingual': _metadata(
          source['creator_notes_multilingual'],
          0,
        ),
      if (source['source'] is List) 'source': _metadata(strings('source'), 0),
      for (final key in ['creation_date', 'modification_date'])
        if (source[key] is int) key: source[key],
      for (final k in fields.keys) k: text(k),
      for (final k in ['creator_notes', 'creator', 'character_version'])
        k: text(k),
      'alternate_greetings': strings('alternate_greetings'),
      'tags': strings('tags'),
      if (book != null) 'character_book': _metadata(book, 0),
      'extensions': _metadata(extensions ?? {}, 0),
    };
  }

  // 卡片中未知的普通资料可以往返。连接配置、脚本、凭据、授权与本地路径不随卡迁移。
  static final _privateKey = RegExp(
    r'^(?:idtoken|token|key|password|passphrase|bearer|authorization|cookies?|headers?|cwd|path|files?'
    r'|providers?|connections?|tools?|permissions?|grants?|mcp|harness|scripts?|secrets?|credentials?'
    r'|chats?|conversations?|history|messages?|sessions?|agents?|assistants?|accounts?|backups?|vault|databases?)$'
    r'|(?:tokens?|password|secrets?|authorization|headers?|privatekey)$|^(?:harness|provider|mcp)'
    r'|(?:chathistory|currentagent|apikey|accesstoken|refreshtoken|authheader|customheaders|keypool'
    r'|privatekey|password|secretkey|credential|toolpolicy|disabledtools|toolauthorization|endpoint'
    r'|baseurl|filepath|localpath|scriptcode|regexscripts|mcpserver|toolgrant|toolconfig|workflow|shellcommand)',
  );
  static final _localPath = RegExp(
    r'^(?:[A-Za-z]:[\\/]|/|~[/\\]|\\\\|file:|content:|image:|data:)',
    caseSensitive: false,
  );
  static final _fieldPunctuation = RegExp('[^a-z0-9]');
  static final _webUrl = RegExp(r'^https?://', caseSensitive: false);
  static String _key(String key) =>
      key.toLowerCase().replaceAll(_fieldPunctuation, '');

  static bool _privateValue(String value) {
    final text = value.trimLeft();
    if (_localPath.hasMatch(text)) return true;
    if (!_webUrl.hasMatch(text)) {
      return false;
    }
    final uri = Uri.tryParse(text);
    if (uri == null) return true;
    return uri.userInfo.isNotEmpty ||
        uri.queryParameters.keys.any((key) => _privateKey.hasMatch(_key(key)));
  }

  static dynamic _metadata(dynamic value, int depth) {
    if (depth > 32) throw const FormatException('角色资料的嵌套层级过深');
    if (value is Map) {
      return <String, dynamic>{
        for (final e in value.entries)
          if (e.key is String &&
              !_privateKey.hasMatch(_key(e.key as String)) &&
              !(e.value is String && _privateValue(e.value as String)))
            e.key as String: _metadata(e.value, depth + 1),
      };
    }
    if (value is List) {
      return [
        for (final v in value)
          if (v is! String || !_privateValue(v)) _metadata(v, depth + 1),
      ];
    }
    return value;
  }

  static dynamic _canonical(dynamic value) {
    if (value is Map<String, dynamic>) {
      return SplayTreeMap<String, dynamic>.from(
        value.map((k, v) => MapEntry(k, _canonical(v))),
      );
    }
    if (value is List) return value.map(_canonical).toList();
    return value;
  }

  static List<String> _openings(Object? first, Object? alternatives) {
    final ordered = <String>{};
    void add(Object? value) {
      if (value is! String || value.length > _maxField) return;
      final text = value.trim();
      if (text.isNotEmpty) ordered.add(text);
    }

    add(first);
    if (alternatives is List && alternatives.length <= 512) {
      for (final value in alternatives) {
        add(value);
      }
    }
    return List.unmodifiable(ordered);
  }

  // Agent 资料不可变，正在输入和滚动时可以复用已经解析的卡片。
  static final _storedOpenings = Expando<List<String>>();

  static String openingFor(OxAgentSummary? author) =>
      openingsFor(author).firstOrNull ?? '';

  static List<String> openingsFor(OxAgentSummary? author) {
    if (author == null || author.characterCardJson.isEmpty) return const [];
    return _storedOpenings[author] ??= _readOpenings(author.characterCardJson);
  }

  static List<String> _readOpenings(String source) {
    if (source.length > maxJsonBytes) return const [];
    try {
      final saved = jsonDecode(source);
      final data = saved is Map ? (saved['data'] ?? saved) : null;
      if (data is Map) {
        return _openings(data['first_mes'], data['alternate_greetings']);
      }
    } on FormatException {
      return const [];
    }
    return const [];
  }

  static OxCharacterCard fromAgent(
    OxAgentSummary agent, {
    bool useStandaloneBook = true,
  }) {
    final stored = agent.characterCardJson;
    if (utf8.encode(stored).length > maxJsonBytes) {
      throw const FormatException('原卡资料超过 4 MB');
    }
    final saved = stored.isEmpty ? <String, dynamic>{} : jsonDecode(stored);
    final source = saved is Map ? (saved['data'] ?? saved) : null;
    final v3 = saved is Map && saved['version'] == 3;
    if (source is! Map<String, dynamic>) {
      throw const FormatException('该 Agent 的原卡资料有误');
    }
    final data = _portable(source);
    final original = OxCharacterCard._(data, '');
    if (stored.isEmpty || agent.systemPrompt != original.localPrompt) {
      final parsed = _parsePrompt(
        agent.systemPrompt,
        imported: stored.isNotEmpty,
      );
      for (final key in _sections.keys) {
        // 原卡的开场白独立于人物设定，编辑正文不能覆盖该字段。
        if (key == 'first_mes' && stored.isNotEmpty) continue;
        final next = parsed[key] ?? '';
        final previous = const LineSplitter()
            .convert(original.field(key))
            .join('\n')
            .trimRight();
        if (next != previous) data[key] = next;
      }
    }
    if (agent.standaloneBook case final attachment? when useStandaloneBook) {
      data['character_book'] = attachment.source.forCard();
    }
    final modules = agent.promptModules.where(
      (m) =>
          m.enabled &&
          !m.builtIn &&
          m.writingStyle == null &&
          m.environment == OxPromptEnvironment.any &&
          m.content.trim().isNotEmpty,
    );
    if (modules.isNotEmpty) {
      data['personality'] = [
        if ((data['personality'] as String).isNotEmpty) data['personality'],
        for (final m in modules) '## ${m.title}\n${m.content}',
      ].join('\n\n');
    }
    data['name'] = agent.name.trim().isEmpty ? 'Character Card' : agent.name;
    return OxCharacterCard._(_portable(data), '', v3: v3);
  }

  static final _fence = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)$');

  static Map<String, String> _parsePrompt(
    String prompt, {
    required bool imported,
  }) {
    final headings = {
      for (final entry in _sections.entries)
        if (!imported || entry.key != 'first_mes')
          '## ${entry.value}': entry.key,
    };
    final parts = <String, List<String>>{};
    String? section, fence;
    for (final line in const LineSplitter().convert(prompt)) {
      final key = fence == null ? headings[line] : null;
      final match = _fence.firstMatch(line);
      if (match != null) {
        final marker = match[1]!;
        if (fence == null) {
          if (marker[0] == '~' || !match[2]!.contains('`')) fence = marker;
        } else if (marker.startsWith(fence) && match[2]!.trim().isEmpty) {
          fence = null;
        }
      }
      if (key != null) {
        section = key;
        if (parts.containsKey(key)) return {'description': prompt};
        parts[key] = [];
      } else if (section != null) {
        parts[section]!.add(line);
      } else if (line.trim().isNotEmpty) {
        return {'description': prompt};
      }
    }
    return parts.map((k, v) => MapEntry(k, v.join('\n').trimRight()));
  }

  static const _v3Fields = {
    'assets',
    'nickname',
    'group_only_greetings',
    'creator_notes_multilingual',
    'source',
    'creation_date',
    'modification_date',
  };

  Uint8List jsonBytes({bool asV2 = false}) {
    final third = v3 && !asV2;
    final root = {
      'spec': third ? 'chara_card_v3' : 'chara_card_v2',
      'spec_version': third ? '3.0' : '2.0',
      'data': {
        for (final e in _data.entries)
          if (!asV2 || !_v3Fields.contains(e.key)) e.key: e.value,
      },
      for (final k in ['name', 'description', 'first_mes']) k: field(k),
    };
    final formatted = utf8.encode(
      const JsonEncoder.withIndent('  ').convert(root),
    );
    if (formatted.length <= maxJsonBytes) return formatted;
    final compact = utf8.encode(jsonEncode(root));
    if (compact.length > maxJsonBytes) {
      throw const FormatException('角色卡 JSON 超过 4 MB');
    }
    return compact;
  }
}
