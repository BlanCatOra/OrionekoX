@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/attachments/ox_native_archive.dart';

const _budget = 32 * 1024 * 1024;
const _timeout = 4000;
const _sevenZip = OxNativeArchiveFormat.sevenZip;
const _rar = OxNativeArchiveFormat.rar;

// 7z 中包含空的 empty.txt 和由 i % 251 生成的 100000 字节 block.bin。
const _emptyAndBlock =
    'N3q8ryccAASl4oLanwEAAAAAAAAhAAAAAAAAAMa+9IHhhp8BN10AAABSUAqE+ZuygCGpadYn'
    '4D4GWl8EjVPUBLo5VwUJwVUk3p24cVkxYKGf+W9Jc/LI6oy6GospaSGA/jODZq9GbeyeiYoL'
    'g/A8DomOP+1f556Q2Rz/MvSy4DlRstIUFbTFcbrbBuN5mp+7OMGwAKyTC6oGGQMSCBVbm8hI'
    '8DIu/i2gh8jwpODSUeuNZ1aSsk2ExfGGMd9qYlvCeS3Z9zxzunR0B9g8qVYiJKFm+FqEXzBn'
    '0vZLSS5/IOvb+BAOlHh3xz9r77TNleJv9kRuBs8LghrL23rwV42Y/5DAPubBEkF17gOeqOh6'
    'BJXRvsB+Z3J64Lq9Wf/L3bPS0+wj+QueNz2/1YNSigbtQf0T+4UAjf86gCaAg1GsK26oKzSu'
    'Wznqv4YifCxE9b3RP/BsGcIMvxUKOKifdgAAAACBMweuD9U5NzTXJNP+s3AiCOhqI5Ci2d6E'
    '4TIFgVDdWY4gfIDr66Dhq3rrdiGMhzbWXZ5iLaDOmg0mHO/5f8FfY8dmVg8jhrcq++cutjQB'
    'IhjU+dz6X9jkOg0lmnagFwaBPwEJYAAHCwEAASMDAQEFXQAQAAAMZgoBqP8yQgAA';

Matcher _failsWith(OxNativeArchiveError code) => throwsA(
  isA<OxNativeArchiveException>()
      .having((error) => error.code, 'code', code)
      .having((error) => error.message, 'message', code.message),
);

void main() {
  final library = Platform.environment['OX_NATIVE_ARCHIVE_TEST_LIBRARY'];
  final fixtures = Platform.environment['OX_NATIVE_ARCHIVE_TEST_FIXTURES'];
  late Directory scratch;
  setUp(
    () => scratch = Directory.systemTemp.createTempSync('ox-native-archive-'),
  );
  tearDown(() => scratch.deleteSync(recursive: true));

  OxNativeArchive openFixture(String name, OxNativeArchiveFormat format) {
    final file = File('$fixtures/$name');
    return OxNativeArchive.openPath(
      file.resolveSymbolicLinksSync(),
      expectedBytes: file.lengthSync(),
      format: format,
      byteBudget: _budget,
      timeoutMs: _timeout,
      libraryPath: library,
    );
  }

  test('空输入、编码大小和非规范路径在进入原生调用前校验', () {
    final invalidLibrary = '${scratch.path}/missing.so';
    expect(
      () => OxNativeArchive.openBytes(
        Uint8List(0),
        format: _sevenZip,
        byteBudget: _budget,
        timeoutMs: _timeout,
        libraryPath: invalidLibrary,
      ),
      _failsWith(OxNativeArchiveError.arguments),
    );
    expect(
      () => OxNativeArchive.openBytes(
        Uint8List(_budget + 1),
        format: _sevenZip,
        byteBudget: _budget,
        timeoutMs: _timeout,
        libraryPath: invalidLibrary,
      ),
      _failsWith(OxNativeArchiveError.limit),
    );
    expect(
      () => OxNativeArchive.openPath(
        '/archive.7z',
        expectedBytes: 128 * 1024 * 1024 + 1,
        format: _sevenZip,
        byteBudget: _budget,
        timeoutMs: _timeout,
        libraryPath: invalidLibrary,
      ),
      _failsWith(OxNativeArchiveError.limit),
    );
    expect(
      () => OxNativeArchive.openPath(
        '/archive.7z\u0000-other',
        expectedBytes: 1,
        format: _sevenZip,
        byteBudget: _budget,
        timeoutMs: _timeout,
        libraryPath: invalidLibrary,
      ),
      _failsWith(OxNativeArchiveError.arguments),
    );
  });

  test('共享库缺失返回组件不可用错误', () {
    expect(
      () => OxNativeArchive.openBytes(
        Uint8List(32),
        format: _sevenZip,
        byteBudget: _budget,
        timeoutMs: _timeout,
        libraryPath: '${scratch.path}/missing.so',
      ),
      _failsWith(OxNativeArchiveError.unavailable),
    );
  });

  group(
    '真实共享库',
    () {
      test('读取空普通成员和跨 64 KiB 的成员，精确到成员结束', () {
        final reader = OxNativeArchive.openBytes(
          base64Decode(_emptyAndBlock),
          format: _sevenZip,
          byteBudget: 100000,
          timeoutMs: _timeout,
          libraryPath: library,
        );
        try {
          const sizes = {'empty.txt': 0, 'block.bin': 100000};
          final names = <String>{};
          while (true) {
            final entry = reader.next();
            if (entry == null) break;
            expect(entry.kind, OxNativeArchiveEntryKind.regular);
            expect(entry.size, sizes[entry.name]);
            final bytes = reader.readCurrent(byteBudget: entry.size);
            expect(bytes, hasLength(entry.size));
            names.add(entry.name);
            if (entry.name == 'block.bin') {
              expect(
                sha256.convert(bytes).toString(),
                'cd2df694e424bc7968cc37f47751019e5ca0cd1bdf2e479ea537c3a1c32ee1aa',
              );
            }
          }
          expect(names, sizes.keys.toSet());
        } finally {
          reader.close();
        }
      });

      test('在 isolate 内读取 7z 中嵌套的 RAR 并复制 UTF-8 元数据', () async {
        final path = File('$fixtures/nested.7z').resolveSymbolicLinksSync();
        final result = await Isolate.run(() {
          final outer = OxNativeArchive.openPath(
            path,
            expectedBytes: File(path).lengthSync(),
            format: _sevenZip,
            byteBudget: _budget,
            timeoutMs: _timeout,
            libraryPath: library,
          );
          try {
            final outerEntry = outer.next()!;
            final image = outer.readCurrent();
            final inner = OxNativeArchive.openBytes(
              image,
              format: _rar,
              byteBudget: _budget,
              timeoutMs: _timeout,
              libraryPath: library,
            );
            image.fillRange(0, image.length, 0);
            try {
              final innerEntry = inner.next()!;
              final bytes = inner.readCurrent(byteBudget: innerEntry.size);
              final innerEnd = inner.next();
              final outerEnd = outer.next();
              inner.verifySource();
              outer.verifySource();
              return (
                outer: outerEntry,
                inner: innerEntry,
                digest: sha256.convert(bytes).toString(),
                eof: innerEnd == null && outerEnd == null,
              );
            } finally {
              inner.close();
            }
          } finally {
            outer.close();
          }
        });
        expect(result.outer.name, '层/第二层.rar');
        expect(result.outer.ordinal, 0);
        expect(result.inner.name, 'test.bin');
        expect(result.inner.size, 1200);
        expect(
          result.digest,
          '588870a2dade35c2650fbb7898c9a9c7f21fce7c281198604e8d0c9737f2c375',
        );
        expect(result.eof, isTrue);
      });

      test('成员额度、目录跳过、原件核对和重复关闭', () {
        final reader = openFixture('auth-LZMA2.7z', _sevenZip);
        OxNativeArchiveEntry? directory;
        try {
          directory = reader.next();
          expect(directory?.kind, OxNativeArchiveEntryKind.directory);
          expect(
            () => reader.readCurrent(),
            _failsWith(OxNativeArchiveError.noCurrentFile),
          );
          expect(reader.next()?.ordinal, 1);
          final member = reader.next()!;
          expect(member.ordinal, 2);
          expect(member.kind, OxNativeArchiveEntryKind.regular);
          expect(
            () => reader.readCurrent(byteBudget: member.size - 1),
            _failsWith(OxNativeArchiveError.limit),
          );
          expect(
            reader.readCurrent(byteBudget: member.size),
            hasLength(member.size),
          );
          expect(
            () => reader.readCurrent(),
            _failsWith(OxNativeArchiveError.noCurrentFile),
          );
          expect(reader.next()?.name, '子目录/多层/报告.txt');
          reader.verifySource();
          expect(reader.next(), isNull);
          expect(reader.next(), isNull);
        } finally {
          reader.close();
          reader.close();
        }
        expect(directory?.name, '子目录/');
        expect(reader.next, _failsWith(OxNativeArchiveError.closed));
        expect(reader.verifySource, _failsWith(OxNativeArchiveError.closed));
      });

      test('RAR 中链接作为独立的不可读取类型返回', () {
        final reader = openFixture('rar4-normal.rar', _rar);
        try {
          expect(reader.next()?.kind, OxNativeArchiveEntryKind.regular);
          final link = reader.next()!;
          expect(
            (link.ordinal, link.kind),
            (1, OxNativeArchiveEntryKind.other),
          );
          expect(
            () => reader.readCurrent(),
            _failsWith(OxNativeArchiveError.noCurrentFile),
          );
          expect(reader.next()?.kind, OxNativeArchiveEntryKind.regular);
        } finally {
          reader.close();
        }
      });

      test('原生读取超限后仍可识别同长度的原件替换', () {
        final source = File('$fixtures/ratio.7z')
            .copySync('${scratch.path}/ratio.7z');
        final path = source.resolveSymbolicLinksSync();
        final reader = OxNativeArchive.openPath(
          path,
          expectedBytes: source.lengthSync(),
          format: _sevenZip,
          byteBudget: _budget,
          timeoutMs: _timeout,
          libraryPath: library,
        );
        try {
          expect(reader.next, _failsWith(OxNativeArchiveError.limit));
          expect(reader.verifySource, _failsWith(OxNativeArchiveError.limit));
          final replacement = source.copySync('${scratch.path}/replacement.7z');
          replacement.renameSync(path);
          expect(reader.verifySource, _failsWith(OxNativeArchiveError.changed));
        } finally {
          reader.close();
        }
      });

      test('原生接口区分加密、分卷和截断', () {
        const cases = [
          ('sealed.7z', _sevenZip, OxNativeArchiveError.encrypted),
          ('rar5-split.rar', _rar, OxNativeArchiveError.split),
          ('incomplete.7z', _sevenZip, OxNativeArchiveError.incomplete),
        ];
        for (final (name, format, code) in cases) {
          expect(
            () {
              final reader = openFixture(name, format);
              try {
                while (true) {
                  final entry = reader.next();
                  if (entry == null) break;
                  if (entry.kind == OxNativeArchiveEntryKind.regular) {
                    reader.readCurrent();
                  }
                }
              } finally {
                reader.close();
              }
            },
            _failsWith(code),
            reason: name,
          );
        }
      });
    },
    skip: library == null || fixtures == null
        ? '设置 OX_NATIVE_ARCHIVE_TEST_LIBRARY 和 OX_NATIVE_ARCHIVE_TEST_FIXTURES 后运行原生接口验证。'
        : false,
  );
}
