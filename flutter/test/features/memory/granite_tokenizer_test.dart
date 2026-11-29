import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/memory/ox_granite_tokenizer.dart';

void main() {
  late OxGraniteTokenizer tokenizer;
  setUpAll(() => tokenizer = OxGraniteTokenizer(_syntheticTokenizer()));

  test('优先使用完整词元，按合并顺序和从左到右的位置处理其余词元', () {
    expect(tokenizer.encode('abc'), [179934, 258, 179938]);
    expect(tokenizer.encode('abcd'), [179934, 97, 257, 100, 179938]);
    expect(tokenizer.encode('aaaaa'), [179934, 259, 259, 97, 179938]);
    expect(tokenizer.encode('\x00abc'), [179934, 97, 257, 179938]);
  });

  test('按 Unicode 16.0 拆分大小写、数字和空白', () {
    expect(tokenizer.encode('1234'), [179934, 260, 52, 179938]);
    expect(tokenizer.encode('  x'), [179934, 32, 261, 179938]);
    expect(tokenizer.encode('\u0085\u0085x'), [179934, 194, 133, 262, 179938]);
    expect(tokenizer.encode('\ufeffx'), [179934, 263, 179938]);
    expect(tokenizer.encode('A\u{10940}x'), [179934, 65, 264, 179938]);
    expect(tokenizer.encode('A\u1c89x'), [179934, 265, 179938]);
  });

  test('按字边界匹配保留标记并为右截断保留起止标记', () {
    const reserved = '<|reserved_200054|>';
    expect(tokenizer.encode(''), [179934, 179938]);
    expect(tokenizer.encode('[MASK]x'), [179934, 179955, 120, 179938]);
    expect(tokenizer.encode('x $reserved'), [179934, 120, 32, 179990, 179938]);
    for (final word in ['a', '猫', '𐐀', '\u200d', '\u0301']) {
      expect(tokenizer.encode('$word$reserved'), isNot(contains(179990)));
      expect(tokenizer.encode('$reserved$word'), isNot(contains(179990)));
    }
    expect(tokenizer.encode('👩$reserved'), contains(179990));
    expect(tokenizer.encode('1234 [MASK] x', maxTokens: 2), [179934, 179938]);
    expect(tokenizer.encode('1234 [MASK] x', maxTokens: 5), [
      179934,
      260,
      52,
      32,
      179938,
    ]);
    expect(() => tokenizer.encode('x', maxTokens: 1), throwsRangeError);
  });

  test('从文件分块读取跨块的 UTF-8 词表', () {
    final directory = Directory.systemTemp.createTempSync('ox-tokenizer-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/tokenizer.json');
    final source = _syntheticTokenizer();
    final prefixLength =
        64 * 1024 -
        utf8.encode(source.substring(0, source.indexOf('Â'))).length;
    file.writeAsStringSync('${' ' * (prefixLength - 1)}$source');
    final fromFile = OxGraniteTokenizer.fromFile(file);
    expect(fromFile.encode('A\u1c89x\u0085\u0085x [MASK]'), [
      179934,
      265,
      194,
      133,
      262,
      32,
      179955,
      179938,
    ]);
  });

  test('拒绝使用不同正则的分词配置', () {
    final unsupported = _syntheticTokenizer().replaceFirst(
      'Isolated',
      'Removed',
    );
    expect(() => OxGraniteTokenizer(unsupported), throwsFormatException);
  });

  final source = Platform.environment['OX_GRANITE_TEST_TOKENIZER'];
  test('固定 Granite 词表逐项匹配 Hugging Face tokenizers 0.23.3', () {
    final official = OxGraniteTokenizer.fromFile(File(source!));
    expect(official.encode('桌上有一本 English handbook。'), [
      179934,
      117917,
      4213,
      3602,
      67930,
      7597,
      93476,
      744,
      179938,
    ]);
    expect(official.encode('AཱB  ΣΣδ é [MASK] 哦𠀀😀'), [
      179934,
      32,
      31904,
      109,
      33,
      180,
      21025,
      10531,
      3295,
      279,
      13189,
      180,
      179955,
      36607,
      99,
      170,
      59484,
      182,
      79283,
      179938,
    ]);
    expect(official.encode('\u200d<|reserved_200054|> <|reserved_200054|>'), [
      179934,
      2467,
      27,
      91,
      108398,
      62,
      1132,
      44967,
      91,
      29,
      180,
      179990,
      179938,
    ]);
    expect(official.encode('# script.js\nconst code = n => n + 1;'), [
      179934,
      2,
      11505,
      5298,
      177,
      1621,
      3429,
      274,
      257,
      827,
      257,
      617,
      180,
      16,
      26,
      179938,
    ]);
    expect(official.encode('\x00abcd\x04中文\ufeff'), [
      179934,
      139987,
      10479,
      5480,
      179938,
    ]);
  }, skip: source == null ? '设置 OX_GRANITE_TEST_TOKENIZER 以加载固定词表。' : false);
}

String _syntheticTokenizer() {
  const split =
      r"[^\r\n\p{L}\p{N}]?[\p{Lu}\p{Lt}\p{Lm}\p{Lo}\p{M}]*[\p{Ll}\p{Lm}\p{Lo}\p{M}]+(?i:'s|'t|'re|'ve|'m|'ll|'d)?"
      r"|[^\r\n\p{L}\p{N}]?[\p{Lu}\p{Lt}\p{Lm}\p{Lo}\p{M}]+[\p{Ll}\p{Lm}\p{Lo}\p{M}]*(?i:'s|'t|'re|'ve|'m|'ll|'d)?"
      r'|\p{N}{1,3}| ?[^\s\p{L}\p{N}]+[\r\n/]*|\s*[\r\n]+|\s+(?!\S)|\s+';
  final visible = <int>{
    for (var byte = 33; byte <= 126; byte++) byte,
    for (var byte = 161; byte <= 172; byte++) byte,
    for (var byte = 174; byte <= 255; byte++) byte,
  };
  final escaped = [
    for (var byte = 0; byte < 256; byte++)
      if (!visible.contains(byte)) byte,
  ];
  final alphabet = [
    for (var byte = 0; byte < 256; byte++)
      visible.contains(byte) ? byte : 256 + escaped.indexOf(byte),
  ];
  String piece(String text) =>
      String.fromCharCodes(utf8.encode(text).map((byte) => alphabet[byte]));
  return jsonEncode({
    'version': '1.0',
    'normalizer': null,
    'truncation': {
      'direction': 'Right',
      'max_length': 32768,
      'strategy': 'LongestFirst',
      'stride': 0,
    },
    'padding': {'pad_id': 179935},
    'pre_tokenizer': {
      'type': 'Sequence',
      'pretokenizers': [
        {
          'type': 'Split',
          'pattern': {'Regex': split},
          'behavior': 'Isolated',
          'invert': false,
        },
        {'type': 'ByteLevel', 'add_prefix_space': false, 'use_regex': false},
      ],
    },
    'post_processor': {
      'type': 'TemplateProcessing',
      'single': [
        {
          'SpecialToken': {'id': '<|startoftext|>', 'type_id': 0},
        },
        {
          'Sequence': {'id': 'A', 'type_id': 0},
        },
        {
          'SpecialToken': {'id': '<|return|>', 'type_id': 0},
        },
      ],
      'special_tokens': {
        '<|startoftext|>': {
          'ids': [179934],
        },
        '<|return|>': {
          'ids': [179938],
        },
      },
    },
    'added_tokens': [
      _added(179934, '<|startoftext|>'),
      _added(179935, '<|endoftext|>'),
      _added(179938, '<|return|>'),
      _added(179955, '[MASK]'),
      _added(179990, '<|reserved_200054|>', singleWord: true),
    ],
    'model': {
      'type': 'BPE',
      'dropout': null,
      'unk_token': null,
      'continuing_subword_prefix': null,
      'end_of_word_suffix': null,
      'fuse_unk': false,
      'byte_fallback': false,
      'ignore_merges': true,
      'vocab': {
        for (var byte = 1; byte < 256; byte++)
          String.fromCharCode(alphabet[byte]): byte,
        'ab': 256,
        'bc': 257,
        'abc': 258,
        'aa': 259,
        '123': 260,
        piece(' x'): 261,
        piece('\u0085x'): 262,
        piece('\ufeffx'): 263,
        piece('\u{10940}x'): 264,
        piece('A\u1c89x'): 265,
      },
      'merges': [
        ['b', 'c'],
        ['a', 'b'],
        ['ab', 'c'],
        ['a', 'a'],
      ],
    },
  });
}

Map<String, Object> _added(int id, String content, {bool singleWord = false}) =>
    {
      'id': id,
      'content': content,
      'single_word': singleWord,
      'lstrip': false,
      'rstrip': false,
      'normalized': false,
    };
