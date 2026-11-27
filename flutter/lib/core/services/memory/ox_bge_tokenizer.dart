import 'dart:convert';

/// WordPiece and the case-sensitive BertNormalizer in the pinned BGE Chinese tokenizer.
class OxBgeTokenizer {
  OxBgeTokenizer(String source) {
    final data = jsonDecode(source) as Map;
    final model = data['model'] as Map;
    final normalizer = data['normalizer'] as Map;
    if (model['type'] != 'WordPiece' ||
        model['continuing_subword_prefix'] != '##' ||
        normalizer['lowercase'] != false ||
        normalizer['strip_accents'] == true ||
        normalizer['handle_chinese_chars'] != true ||
        normalizer['clean_text'] != true) {
      throw const FormatException('不支持此分词器配置。');
    }
    _vocab = Map<String, int>.from(model['vocab'] as Map);
    _maxWord = model['max_input_chars_per_word'] as int;
    _unknown = _vocab[model['unk_token']]!;
    _cls = _vocab['[CLS]']!;
    _sep = _vocab['[SEP]']!;
    final special = (data['added_tokens'] as List)
        .cast<Map>()
        .where((t) => t['special'] == true)
        .map((t) => RegExp.escape(t['content'] as String));
    _special = RegExp(special.join('|'));
  }
  late final Map<String, int> _vocab;
  late final RegExp _special;
  late final int _maxWord, _unknown, _cls, _sep;
  static final _space = RegExp(r'^\p{Zs}$', unicode: true);
  static final _control = RegExp(r'^\p{C}$', unicode: true);
  static final _punctuation = RegExp(r'^\p{P}$', unicode: true);

  static bool _chinese(int cp) =>
      (cp >= 0x4e00 && cp <= 0x9fff) ||
      (cp >= 0x3400 && cp <= 0x4dbf) ||
      (cp >= 0x20000 && cp <= 0x2a6df) ||
      (cp >= 0x2a700 && cp <= 0x2b73f) ||
      (cp >= 0x2b740 && cp <= 0x2b81f) ||
      (cp >= 0x2b820 && cp <= 0x2ceaf) ||
      (cp >= 0xf900 && cp <= 0xfaff) ||
      (cp >= 0x2f800 && cp <= 0x2fa1f);

  Iterable<String> _words(String text) sync* {
    var current = StringBuffer();
    for (final cp in text.runes) {
      final char = String.fromCharCode(cp);
      final whitespace =
          cp == 9 || cp == 10 || cp == 13 || cp == 32 || _space.hasMatch(char);
      if (!whitespace && (cp == 0 || cp == 0xfffd || _control.hasMatch(char))) {
        continue;
      }
      final separated =
          _chinese(cp) ||
          (cp >= 33 && cp <= 47) ||
          (cp >= 58 && cp <= 64) ||
          (cp >= 91 && cp <= 96) ||
          (cp >= 123 && cp <= 126) ||
          _punctuation.hasMatch(char);
      if (whitespace || separated) {
        if (current.isNotEmpty) yield current.toString();
        current = StringBuffer();
        if (separated) yield char;
      } else if (current.length <= _maxWord * 2) {
        current.write(char);
      }
    }
    if (current.isNotEmpty) yield current.toString();
  }

  List<int> _pieces(String word) {
    final whole = _vocab[word];
    if (whole != null) return [whole];
    final chars = word.runes.toList();
    if (chars.length > _maxWord) return [_unknown];
    final ids = <int>[];
    var start = 0;
    while (start < chars.length) {
      var end = chars.length;
      int? id;
      while (end > start) {
        final part = String.fromCharCodes(chars, start, end);
        id = _vocab[start == 0 ? part : '##$part'];
        if (id != null) break;
        end--;
      }
      if (id == null) return [_unknown];
      ids.add(id);
      start = end;
    }
    return ids;
  }

  List<int> encode(String text, {int limit = 512}) {
    RangeError.checkValueInInterval(limit, 2, 512, 'limit');
    final ids = <int>[_cls];
    void addWords(String section) {
      for (final word in _words(section)) {
        for (final id in _pieces(word)) {
          if (ids.length >= limit - 1) return;
          ids.add(id);
        }
        if (ids.length >= limit - 1) return;
      }
    }

    var offset = 0;
    for (final special in _special.allMatches(text)) {
      addWords(text.substring(offset, special.start));
      if (ids.length >= limit - 1) break;
      ids.add(_vocab[special[0]]!);
      offset = special.end;
    }
    if (ids.length < limit - 1) addWords(text.substring(offset));
    return ids..add(_sep);
  }
}
