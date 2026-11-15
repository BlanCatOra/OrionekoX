import 'dart:convert';
import 'dart:typed_data';

/// Harness 会话归属与附件校验使用的 SHA-256。
///
/// 会话记录按 `hash(owner)` 分目录、按 `hash(harness + 连接指纹)` 命名，
/// 附件按 `hash(owner + 消息标识)` 与内容摘要绑定归属。这些标识必须与
/// 原生实现逐字节一致，使用相同的 UTF-8 编码与 SHA-256 摘要。
class OxHarnessDigest {
  OxHarnessDigest._();

  /// 对 UTF-8 文本取 SHA-256，返回 64 位小写十六进制。
  static String sha256Hex(String text) => sha256HexBytes(utf8.encode(text));

  /// 对字节序列取 SHA-256，返回 64 位小写十六进制。
  static String sha256HexBytes(List<int> data) {
    final digest = sha256(data);
    final buffer = StringBuffer();
    for (final byte in digest) {
      buffer.write(byte.toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  /// 对字节序列取 SHA-256，返回 32 字节摘要。
  static Uint8List sha256(List<int> data) {
    final state = Uint32List.fromList(<int>[
      0x6a09e667,
      0xbb67ae85,
      0x3c6ef372,
      0xa54ff53a,
      0x510e527f,
      0x9b05688c,
      0x1f83d9ab,
      0x5be0cd19,
    ]);

    final bitLength = data.length * 8;
    final paddedLength = ((data.length + 9 + 63) ~/ 64) * 64;
    final block = Uint8List(paddedLength);
    block.setRange(0, data.length, data);
    block[data.length] = 0x80;
    final view = ByteData.sublistView(block);
    view.setUint32(paddedLength - 8, (bitLength ~/ 0x100000000) & 0xffffffff);
    view.setUint32(paddedLength - 4, bitLength & 0xffffffff);

    final schedule = Uint32List(64);
    for (var offset = 0; offset < paddedLength; offset += 64) {
      for (var i = 0; i < 16; i++) {
        schedule[i] = view.getUint32(offset + i * 4);
      }
      for (var i = 16; i < 64; i++) {
        final w15 = schedule[i - 15];
        final w2 = schedule[i - 2];
        final s0 = _rotateRight(w15, 7) ^ _rotateRight(w15, 18) ^ (w15 >> 3);
        final s1 = _rotateRight(w2, 17) ^ _rotateRight(w2, 19) ^ (w2 >> 10);
        schedule[i] =
            (schedule[i - 16] + s0 + schedule[i - 7] + s1) & 0xffffffff;
      }

      var a = state[0];
      var b = state[1];
      var c = state[2];
      var d = state[3];
      var e = state[4];
      var f = state[5];
      var g = state[6];
      var h = state[7];

      for (var i = 0; i < 64; i++) {
        final s1 = _rotateRight(e, 6) ^ _rotateRight(e, 11) ^ _rotateRight(e, 25);
        final choice = (e & f) ^ ((~e & 0xffffffff) & g);
        final temp1 = (h + s1 + choice + _roundConstants[i] + schedule[i]) & 0xffffffff;
        final s0 = _rotateRight(a, 2) ^ _rotateRight(a, 13) ^ _rotateRight(a, 22);
        final majority = (a & b) ^ (a & c) ^ (b & c);
        final temp2 = (s0 + majority) & 0xffffffff;

        h = g;
        g = f;
        f = e;
        e = (d + temp1) & 0xffffffff;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & 0xffffffff;
      }

      state[0] = (state[0] + a) & 0xffffffff;
      state[1] = (state[1] + b) & 0xffffffff;
      state[2] = (state[2] + c) & 0xffffffff;
      state[3] = (state[3] + d) & 0xffffffff;
      state[4] = (state[4] + e) & 0xffffffff;
      state[5] = (state[5] + f) & 0xffffffff;
      state[6] = (state[6] + g) & 0xffffffff;
      state[7] = (state[7] + h) & 0xffffffff;
    }

    final out = Uint8List(32);
    final outView = ByteData.sublistView(out);
    for (var i = 0; i < 8; i++) {
      outView.setUint32(i * 4, state[i]);
    }
    return out;
  }

  static int _rotateRight(int value, int bits) =>
      ((value >> bits) | (value << (32 - bits))) & 0xffffffff;

  /// 建一个增量摘要器：分片喂入，最后取十六进制结果。
  ///
  /// 附件按 64 MB 上限校验，不能整份读进内存，因此提供流式接口。
  static OxSha256 createIncremental() => OxSha256();

  static const List<int> _roundConstants = <int>[
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5,
    0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
    0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc,
    0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7,
    0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
    0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3,
    0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5,
    0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
    0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];
}

/// 增量 SHA-256。
///
/// 附件按 64 MB 上限校验，不能整份读进内存；分片喂入后取 [hex]。
class OxSha256 {
  OxSha256();

  final Uint32List _state = Uint32List.fromList(<int>[
    0x6a09e667,
    0xbb67ae85,
    0x3c6ef372,
    0xa54ff53a,
    0x510e527f,
    0x9b05688c,
    0x1f83d9ab,
    0x5be0cd19,
  ]);

  final Uint8List _block = Uint8List(64);
  final Uint32List _schedule = Uint32List(64);
  int _blockLength = 0;
  int _totalBytes = 0;
  String? _cachedHex;

  /// 追加一片数据。
  void add(List<int> chunk) {
    _cachedHex = null;
    var offset = 0;
    while (offset < chunk.length) {
      final room = 64 - _blockLength;
      final remaining = chunk.length - offset;
      final take = room < remaining ? room : remaining;
      _block.setRange(_blockLength, _blockLength + take, chunk, offset);
      _blockLength += take;
      offset += take;
      _totalBytes += take;
      if (_blockLength == 64) {
        _compress(_block);
        _blockLength = 0;
      }
    }
  }

  /// 结束并返回 64 位小写十六进制摘要。可重复调用。
  String get hex {
    final cached = _cachedHex;
    if (cached != null) return cached;

    final bitLength = _totalBytes * 8;
    final padding = Uint8List(_blockLength < 56 ? 64 : 128);
    padding.setRange(0, _blockLength, _block);
    padding[_blockLength] = 0x80;
    final view = ByteData.sublistView(padding);
    view.setUint32(
      padding.length - 8,
      (bitLength ~/ 0x100000000) & 0xffffffff,
    );
    view.setUint32(padding.length - 4, bitLength & 0xffffffff);
    for (var offset = 0; offset < padding.length; offset += 64) {
      _compress(Uint8List.sublistView(padding, offset, offset + 64));
    }

    final out = Uint8List(32);
    final outView = ByteData.sublistView(out);
    for (var i = 0; i < 8; i++) {
      outView.setUint32(i * 4, _state[i]);
    }
    final buffer = StringBuffer();
    for (final byte in out) {
      buffer.write(byte.toRadixString(16).padLeft(2, '0'));
    }
    _cachedHex = buffer.toString();
    return _cachedHex!;
  }

  void _compress(Uint8List block) {
    final view = ByteData.sublistView(block);
    for (var i = 0; i < 16; i++) {
      _schedule[i] = view.getUint32(i * 4);
    }
    for (var i = 16; i < 64; i++) {
      final w15 = _schedule[i - 15];
      final w2 = _schedule[i - 2];
      final s0 = _rotr(w15, 7) ^ _rotr(w15, 18) ^ (w15 >> 3);
      final s1 = _rotr(w2, 17) ^ _rotr(w2, 19) ^ (w2 >> 10);
      _schedule[i] =
          (_schedule[i - 16] + s0 + _schedule[i - 7] + s1) & 0xffffffff;
    }

    var a = _state[0];
    var b = _state[1];
    var c = _state[2];
    var d = _state[3];
    var e = _state[4];
    var f = _state[5];
    var g = _state[6];
    var h = _state[7];

    for (var i = 0; i < 64; i++) {
      final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
      final choice = (e & f) ^ ((~e & 0xffffffff) & g);
      final temp1 = (h +
              s1 +
              choice +
              OxHarnessDigest._roundConstants[i] +
              _schedule[i]) &
          0xffffffff;
      final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
      final majority = (a & b) ^ (a & c) ^ (b & c);
      final temp2 = (s0 + majority) & 0xffffffff;

      h = g;
      g = f;
      f = e;
      e = (d + temp1) & 0xffffffff;
      d = c;
      c = b;
      b = a;
      a = (temp1 + temp2) & 0xffffffff;
    }

    _state[0] = (_state[0] + a) & 0xffffffff;
    _state[1] = (_state[1] + b) & 0xffffffff;
    _state[2] = (_state[2] + c) & 0xffffffff;
    _state[3] = (_state[3] + d) & 0xffffffff;
    _state[4] = (_state[4] + e) & 0xffffffff;
    _state[5] = (_state[5] + f) & 0xffffffff;
    _state[6] = (_state[6] + g) & 0xffffffff;
    _state[7] = (_state[7] + h) & 0xffffffff;
  }

  static int _rotr(int value, int bits) =>
      ((value >> bits) | (value << (32 - bits))) & 0xffffffff;
}
