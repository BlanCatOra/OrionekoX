import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_vision_encoder.dart';
import 'package:ox_cpu_embedding/ox_cpu_embedding.dart';

void main() {
  test('编码器按需加载并检查输入长度和关闭状态', () {
    final encoder = OxWorkspaceVisionEncoder.open('');
    expect(() => encoder.embedImage(Float32List(1)), throwsArgumentError);
    encoder.close();
    encoder.close();
    expect(() => encoder.embedText('一张照片'), throwsStateError);
    expect(() => encoder.embedImage(Float32List(1)), throwsStateError);
  });

  test('分词器拒绝截断的词表', () {
    final directory = Directory.systemTemp.createTempSync('ox-siglip2-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/tokenizer.model')
      ..writeAsBytesSync([0x0a, 0x05]);
    expect(() => OxSiglip2Tokenizer.fromFile(file), throwsFormatException);
  });

  final directory = Platform.environment['OX_TEST_SIGLIP2_DIRECTORY'];
  final skip = directory == null ? '需要本机 SigLIP 2 模型文件。' : false;

  test('固定词表逐项匹配 SentencePiece 参考分词', skip: skip, () {
    final tokenizer = OxSiglip2Tokenizer.fromFile(
      File('$directory/tokenizer.model'),
    );
    // SentencePiece 0.2.1 与 Hugging Face tokenizers 的 Unicode 小写规整。
    const fixtures = <String, List<int>>{
      '': [1],
      'Hello WORLD!': [17534, 2134, 235341, 1],
      '蓝色轿车停在花园旁。': [
        129573,
        241945,
        236178,
        236934,
        235473,
        135730,
        237789,
        235362,
        1,
      ],
      '  Cats, DOGS!\n\t鸟  ': [
        139,
        34371,
        235269,
        12075,
        235341,
        108,
        226,
        238621,
        139,
        1,
      ],
      'ΟΣ İ CAFÉ': [235468, 235552, 496, 241780, 18688, 1],
      'rare \u{100001}': [25516, 235248, 461, 345, 345, 346, 1],
      'A<eos><start_of_turn>B': [235250, 235322, 96396, 235313, 106, 235268, 1],
      'sentence\uFEFFpiece': [47366, 235705, 17143, 1],
    };
    for (final MapEntry(:key, :value) in fixtures.entries) {
      expect(tokenizer.encode(key), [
        ...value,
        ...List.filled(64 - value.length, 0),
      ], reason: key);
    }
    expect(tokenizer.encode('blue ' * 120), [
      8796,
      ...List.filled(62, 3868),
      1,
    ]);
  });

  test('图文两塔输出单位向量并匹配同色语义', skip: skip, () {
    final encoder = OxWorkspaceVisionEncoder.open(directory!);
    addTearDown(encoder.close);
    final red = encoder.embedImage(_solidColor(0));
    final blue = encoder.embedImage(_solidColor(2));
    final redQuery = encoder.embedText('红色方块');
    final blueQuery = encoder.embedText('A BLUE SQUARE');

    for (final vector in [red, blue, redQuery, blueQuery]) {
      expect(vector, hasLength(768));
      expect(vector.every((value) => value.isFinite), isTrue);
      expect(math.sqrt(_dot(vector, vector)), closeTo(1, 1e-6));
    }
    expect(_dot(redQuery, red) - _dot(redQuery, blue), greaterThan(0.015));
    expect(_dot(blueQuery, blue) - _dot(blueQuery, red), greaterThan(0.015));

    final invalid = _solidColor(0)..[0] = double.nan;
    expect(() => encoder.embedImage(invalid), throwsStateError);
  });

  test('文本会话拒绝图像塔的输入签名', skip: skip, () {
    expect(
      () => OxCpuSiglip2Session.openText(
        '$directory/vision_model_quantized.onnx',
      ),
      throwsStateError,
    );
  });
}

Float32List _solidColor(int channel) {
  const plane = 224 * 224;
  return Float32List(3 * plane)
    ..fillRange(0, 3 * plane, -1)
    ..fillRange(channel * plane, (channel + 1) * plane, 1);
}

double _dot(Float32List a, Float32List b) {
  var sum = 0.0;
  for (var i = 0; i < a.length; i++) {
    sum += a[i] * b[i];
  }
  return sum;
}
