import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';

/// 系统文件选择器的路径、权限、取消和容量边界。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('orionekox/file_picker');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  /// 通过模拟的平台通道返回选择结果。
  OxFilePickerService service() =>
      OxFilePickerService(useDesktopPicker: false);

  /// 装一个假的平台实现。
  void installFake(Future<Object?> Function(MethodCall call) handler) {
    messenger.setMockMethodCallHandler(channel, handler);
  }

  /// 造一个临时文件，返回路径。
  Future<File> makeFile(String name, int bytes) async {
    final dir = await Directory.systemTemp.createTemp('picker_test_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/$name');
    final handle = await file.open(mode: FileMode.write);
    try {
      await handle.truncate(bytes);
    } finally {
      await handle.close();
    }
    return file;
  }

  group('选中文件', () {
    test('返回真实路径、文件名与字节数', () async {
      final f = await makeFile('note.txt', 128);
      installFake((call) async {
        expect(call.method, 'pickFiles');
        return <String>[f.path];
      });
      final result = await service().pickFiles();
      expect(result.outcome, OxPickOutcome.selected);
      expect(result.files, hasLength(1));
      expect(result.files.first.path, f.path);
      expect(result.files.first.name, 'note.txt');
      expect(result.files.first.sizeBytes, 128);
    });

    test('选择后文件增长时按实际读取字节数限制文本导入', () async {
      final file = await makeFile('profile.json', 0);
      await file.writeAsString('核对书目📚');
      installFake((_) async => [file.path]);
      final picked = (await service().pickFiles()).files.single;
      expect(await picked.readUtf8(), '核对书目📚');
      final handle = await file.open(mode: FileMode.append);
      await handle.truncate(OxFilePickerService.maxAttachmentBytes + 1);
      await handle.close();
      await expectLater(picked.readUtf8(), throwsFormatException);
      await file.writeAsBytes([0xc3, 0x28]);
      await expectLater(picked.readUtf8(), throwsFormatException);
    });

    test('多选返回多个文件', () async {
      final a = await makeFile('a.txt', 10);
      final b = await makeFile('b.txt', 20);
      installFake((call) async => <String>[a.path, b.path]);
      final result = await service().pickFiles();
      expect(result.files, hasLength(2));
      expect(result.files.map((f) => f.name), <String>['a.txt', 'b.txt']);
    });

    test('Linux 使用系统窗口返回的路径列表，保留竖线与同名附件', () async {
      final a = await makeFile('目录 | 单据.txt', 3);
      final b = await makeFile('目录 | 单据.txt', 5);
      final desktop = OxFilePickerService(useDesktopPicker: true);
      installFake((call) async {
        expect(call.method, 'pickFiles');
        expect(call.arguments, {'allowMultiple': true});
        return [a.path, b.path];
      });
      final selected = await desktop.pickFiles();
      expect(selected.files.map((f) => f.name), ['目录 | 单据.txt', '目录 | 单据.txt']);
      expect(selected.files.map((f) => f.sizeBytes), [3, 5]);
      installFake((_) async => null);
      expect((await desktop.pickFiles()).outcome, OxPickOutcome.cancelled);
    });

    test('allowMultiple 透传给平台', () async {
      final f = await makeFile('x.txt', 1);
      Object? captured;
      installFake((call) async {
        captured = call.arguments;
        return <String>[f.path];
      });
      await service().pickFiles(allowMultiple: false);
      expect((captured! as Map)['allowMultiple'], false);
    });
  });

  test('仅聊天添加文件和图片时允许在进程重建后恢复选择', () async {
    final calls = <Object?>[];
    installFake((call) async {
      calls.add((call.arguments as Map?)?['chatAttachment']);
      return null;
    });
    final chat = OxFilePickerService(useDesktopPicker: false, chatAttachment: true);
    await chat.pickFiles();
    await chat.pickImages();
    await chat.pickImages(avatar: true);
    await chat.pickWallpaperSource();
    await service().pickFiles();
    await service().pickImages();
    expect(calls, [true, true, null, null, null, null]);
  });

  test('头像使用单张照片通道并区分拒绝、取消与超限', () async {
    for (final code in ['cancel', 'PERMISSION_DENIED', 'FILE_TOO_LARGE']) {
      installFake((call) async {
        expect(call.method, 'pickImages');
        expect(call.arguments, {'allowMultiple': false, 'avatar': true});
        if (code == 'cancel') return <String>[];
        throw PlatformException(code: code);
      });
      final result = await service().pickImages(avatar: true);
      expect(result.files, isEmpty);
      expect(result.outcome, switch (code) {
        'cancel' => OxPickOutcome.cancelled,
        'PERMISSION_DENIED' => OxPickOutcome.permissionDenied,
        _ => OxPickOutcome.overSizeLimit,
      });
    }
  });

  group('取消', () {
    test('平台返回空列表视为取消', () async {
      installFake((call) async => <String>[]);
      final result = await service().pickFiles();
      expect(result.outcome, OxPickOutcome.cancelled);
      expect(result.files, isEmpty);
    });

    test('平台返回 null 视为取消', () async {
      installFake((call) async => null);
      final result = await service().pickFiles();
      expect(result.outcome, OxPickOutcome.cancelled);
    });
  });

  group('权限拒绝', () {
    test('PERMISSION_DENIED 映射成 permissionDenied 并给可操作提示', () async {
      installFake((call) async {
        throw PlatformException(code: 'PERMISSION_DENIED', details: {'name': '画稿'});
      });
      final result = await service().pickFiles();
      expect(result.outcome, OxPickOutcome.permissionDenied);
      expect(result.message, contains('画稿'));
      expect(result.message, contains('原文件的访问权限'));
      expect(result.message, contains('重选'));
    });

    test('其它 PlatformException 映射成 error', () async {
      installFake((call) async {
        throw PlatformException(code: 'COPY_FAILED', message: '复制失败');
      });
      final result = await service().pickFiles();
      expect(result.outcome, OxPickOutcome.error);
      expect(result.message, contains('请重新选择'));
    });

    test('ALREADY_PICKING 映射成 error 不静默', () async {
      installFake((call) async {
        throw PlatformException(code: 'ALREADY_PICKING', message: '已有选择器');
      });
      final result = await service().pickFiles();
      expect(result.outcome, OxPickOutcome.error);
    });
  });

  group('通道缺失', () {
    test('选择器不可用时与用户取消区分', () async {
      // 不装 handler：invokeListMethod 抛 MissingPluginException。
      final result = await service().pickFiles();
      expect(result.outcome, OxPickOutcome.error);
      expect(result.message, contains('无法打开'));
      installFake((_) async => throw PlatformException(code: 'PICKER_UNAVAILABLE'));
      expect((await service().pickFiles()).message, result.message);
    });
  });

  group('大小上限', () {
    test('超过 16 MiB 拒绝并说明是哪个文件', () async {
      final big = await makeFile('huge.bin', 17 * 1024 * 1024);
      installFake((call) async => <String>[big.path]);
      final result = await service().pickFiles();
      expect(result.outcome, OxPickOutcome.overSizeLimit);
      expect(result.message, contains('huge.bin'));
      expect(result.message, contains('16 MiB'));
    });

    test('刚好 16 MiB 通过', () async {
      final edge = await makeFile('edge.bin', 16 * 1024 * 1024);
      installFake((call) async => <String>[edge.path]);
      final result = await service().pickFiles();
      expect(result.outcome, OxPickOutcome.selected);
      expect(result.files.first.sizeBytes, 16 * 1024 * 1024);
    });

    test('多选里有一个超限就整体拒绝', () async {
      final ok = await makeFile('ok.txt', 100);
      final big = await makeFile('big.bin', 20 * 1024 * 1024);
      installFake((call) async => <String>[ok.path, big.path]);
      final result = await service().pickFiles();
      expect(result.outcome, OxPickOutcome.overSizeLimit);
    });

    test('上限常量是 16 MiB', () {
      expect(OxFilePickerService.maxAttachmentBytes, 16 * 1024 * 1024);
    });
  });

  group('文件不存在', () {
    test('移动的原件按名称报错，重新选择空文件仍能计算摘要', () async {
      final empty = await makeFile('empty.txt', 0);
      final moved = await makeFile('notes.txt', 1);
      await moved.rename('${moved.path}.bak');
      final desktop = OxFilePickerService(useDesktopPicker: true);
      installFake((_) async => [empty.path, moved.path]);
      final result = await desktop.pickFiles();
      expect(result.outcome, OxPickOutcome.error);
      expect(result.files, isEmpty);
      expect(result.message, contains('notes.txt'));
      expect(result.message, contains('重新选择'));
      installFake((_) async => [empty.path]);
      final selected = (await desktop.pickFiles()).files.single;
      expect(selected.sizeBytes, 0);
      expect(await selected.fingerprint(),
          'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855');
      await empty.delete();
      await expectLater(selected.fingerprint(), throwsA(
        isA<FormatException>().having((e) => e.message, '文件名', contains('empty.txt')),
      ));
    });

    test('Android 文件回执兼容旧路径并保留无后缀图片的类型', () async {
      final image = await makeFile('封面', 128);
      final text = await makeFile('正文', 4);
      installFake((call) async {
        expect((call.arguments as Map)['includeMime'], isTrue);
        return [
          {'path': image.path, 'mime': 'image/png'},
          text.path,
        ];
      });
      final picked = (await service().pickFiles()).files;
      expect(picked.first.name, '封面');
      expect(picked.first.mime, 'image/png');
      expect(picked.last.mime, isEmpty);
    });
  });

  group('通道名与原生一致', () {
    test('通道名是 orionekox/file_picker', () {
      // 与 OxFilePickerRuntime.CHANNEL 保持一致。
      expect(channel.name, 'orionekox/file_picker');
    });
  });
}
