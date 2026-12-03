import 'dart:convert';

class OxCasualEntry {
  const OxCasualEntry._({
    required this.name,
    required this.meaning,
    this.usage = '',
    this.mood = '',
    this.examples = '',
    this.keywords = const [],
  });

  final String name, meaning, usage, mood, examples;
  final List<String> keywords;

  bool contains(String query) => [
    name,
    meaning,
    usage,
    mood,
    examples,
    ...keywords,
  ].any((s) => s.toLowerCase().contains(query.toLowerCase()));

  Iterable<String> get _terms sync* {
    yield name;
    if (name.contains(_slash)) yield* name.split(_slash);
    yield* keywords;
    for (final m in _replyTo.allMatches(examples)) {
      final phrase = m[1]!.trim();
      if (phrase.length >= 4 && phrase.length <= 48) yield phrase;
    }
  }

  static final _slash = RegExp('[/／]');
  static final _replyTo = RegExp(
    r'^(?:user|用户)\s*[：:]\s*(.+)$',
    multiLine: true,
    caseSensitive: false,
  );
}

/// Markdown headings introduce entries. Only named fields can become context.
class OxCasualDictionary {
  OxCasualDictionary._(this.entries);

  static const maxBytes = 512 * 1024;
  final List<OxCasualEntry> entries;
  static final _heading = RegExp(r'^#{1,6}\s+(?:(\d+)[.．、)]\s*)?(.+)$');
  static final _bullet = RegExp(r'^[-*+]\s+');
  static final _field = RegExp(
    r'^(?:\*\*)?(含义|应用场景|代表情绪|关键词|示例)(?:\*\*)?\s*[：:]\s*(.*)$',
  );
  static final _keywords = RegExp(r'[,，、;；|]');
  static final _controls = RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f]');
  static final _builtin = OxCasualDictionary.read(_markdown);

  factory OxCasualDictionary.read(String markdown) {
    if (markdown.isEmpty) return _builtin;
    if (markdown.length > maxBytes || utf8.encode(markdown).length > maxBytes) {
      throw const FormatException('词库超过 512 KiB');
    }
    if (_controls.hasMatch(markdown)) throw const FormatException('词库包含无效字符');
    final entries = <OxCasualEntry>[];
    final fields = <String, String>{};
    final names = <String>{};
    final examples = <String>[];
    String? name;
    var numbered = false, inExample = false;
    void finish() {
      if (name == null || (fields.isEmpty && !numbered)) return;
      final meaning = fields['含义'] ?? '';
      final n = entries.length + 1;
      if (meaning.isEmpty) throw FormatException('第 $n 条缺少含义');
      if (name!.length > 96 || fields.values.any((s) => s.length > 2000)) {
        throw FormatException('第 $n 条过长');
      }
      if (!names.add(name!.toLowerCase())) throw FormatException('第 $n 条名称重复');
      if (n > 1000) throw const FormatException('最多支持 1000 个词条');
      final keywords = (fields['关键词'] ?? '')
          .split(_keywords)
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toSet();
      final example = examples.join('\n');
      if (keywords.length > 24 || example.length > 4000) {
        throw FormatException('第 $n 条关键词或示例过多');
      }
      entries.add(
        OxCasualEntry._(
          name: name!,
          meaning: meaning,
          usage: fields['应用场景'] ?? '',
          mood: fields['代表情绪'] ?? '',
          examples: example,
          keywords: List.unmodifiable(keywords),
        ),
      );
    }

    for (final line in LineSplitter.split(
      markdown.replaceFirst(RegExp('^\uFEFF'), ''),
    )) {
      final text = line.trim();
      final h = _heading.firstMatch(text);
      if (h != null) {
        finish();
        fields.clear();
        examples.clear();
        name = h[2]!.trim();
        numbered = h[1] != null;
        inExample = false;
      } else if (name != null) {
        final body = text.replaceFirst(_bullet, '');
        final f = _field.firstMatch(body);
        if (f != null) {
          final key = f[1]!;
          if (fields.containsKey(key))
            throw FormatException('第 ${entries.length + 1} 条重复填写$key');
          fields[key] = f[2]!;
          inExample = key == '示例';
          if (inExample && f[2]!.isNotEmpty) examples.add(f[2]!);
        } else if (inExample && text.isNotEmpty && text != '---') {
          examples.add(body);
        }
      }
    }
    finish();
    if (entries.isEmpty) throw const FormatException('没有找到词条，请检查标题和「含义」行');
    return OxCasualDictionary._(List.unmodifiable(entries));
  }

  static final _word = RegExp(r'[a-z0-9_]');
  static final _letter = RegExp(r'[\p{L}\p{N}_]', unicode: true);

  // Short unqualified names should not match inside unrelated words.
  static int _find(String input, String term, bool explicit) {
    if (term.isEmpty) return -1;
    if (input == term) return 0;
    if (term.runes.length < 2) return -1;
    final boundary = !explicit && term.length <= 2 ? _letter : _word;
    for (var i = input.indexOf(term); i >= 0; i = input.indexOf(term, i + 1)) {
      final end = i + term.length;
      if (i > 0 &&
          boundary.hasMatch(term[0]) &&
          boundary.hasMatch(input[i - 1]))
        continue;
      if (end < input.length &&
          boundary.hasMatch(term[term.length - 1]) &&
          boundary.hasMatch(input[end]))
        continue;
      return i;
    }
    return -1;
  }

  /// Prefer specific phrases. Never include the file preamble or example dialogue.
  String match(String question) {
    final input = question.trim().toLowerCase();
    if (input.isEmpty || input.length > 2048) return '';
    final hits = <({OxCasualEntry entry, int start, int length})>[];
    for (final e in entries) {
      var length = 0, start = -1;
      for (final raw in e._terms) {
        final term = raw.trim().toLowerCase();
        if (term.length <= length) continue;
        final i = _find(input, term, e.keywords.contains(raw));
        if (i < 0) continue;
        length = term.length;
        start = i;
      }
      if (start >= 0) hits.add((entry: e, start: start, length: length));
    }
    if (hits.isEmpty) return '';
    hits.sort((a, b) {
      if (a.entry == b.entry) return 0;
      final d = b.length.compareTo(a.length);
      if (d != 0) return d;
      if (a.start != b.start) return a.start.compareTo(b.start);
      final term = input.substring(a.start, a.start + a.length);
      if (a.entry.name.toLowerCase() == term) return -1;
      if (b.entry.name.toLowerCase() == term) return 1;
      return a.entry.name.compareTo(b.entry.name);
    });
    final first = hits.first;
    final rest = hits
        .skip(1)
        .where(
          (h) =>
              h.start >= first.start + first.length ||
              h.start + h.length <= first.start,
        );
    String clip(String s, int count) =>
        String.fromCharCodes(s.runes.take(count));
    return jsonEncode([
      for (final hit in [first, ...rest.take(1)])
        {
          '说法': clip(hit.entry.name, 36),
          '含义': clip(hit.entry.meaning, 48),
          if (hit.entry.usage.isNotEmpty) '语境': clip(hit.entry.usage, 24),
          if (hit.entry.mood.isNotEmpty) '语气': clip(hit.entry.mood, 12),
        },
    ]);
  }
}

const _markdown = '''
### 工牌下班了
含义：忙完了，终于能歇口气。
关键词：刚下班，终于下班
示例：工牌下班了，今晚想吃什么？
### 今晚到这儿
含义：和对方一起给今天收个尾。
关键词：困得睁不开眼，准备睡啦
示例：那今晚到这儿，明天接着聊。
### 好，先听你说
含义：对方想倾诉时先听，别急着出主意。
关键词：想吐个槽，想跟你吐槽
### 分我一口
含义：熟人分享美食时，开个小玩笑。
关键词：刚烤好，吃到好吃的
示例：边上那块脆的，分我一口？
### 原地鼓掌
含义：真心替对方高兴。
关键词：终于考过了，面试过了
### 留个悬念
含义：对方还没看完故事，先别剧透。
关键词：先别剧透，还没追完
### 算我一个
含义：接下对方的邀请。
关键词：陪我玩一局，来猜个谜
### 等等，后来呢
含义：对方讲到转折处，顺着细节追问。
关键词：猜猜后来，没想到居然
### 心落地了
含义：悬着的事终于有了好结果。
关键词：虚惊一场，找回来了
### 慢慢来，我在听
含义：给正在斟酌措辞的人留点时间。
关键词：不知道从哪说，等我想想怎么说
''';
