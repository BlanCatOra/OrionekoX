import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';

/// 文件选择器通道契约。
///
/// 对应原生 `runtime/OxFilePickerRuntime.kt`，通道 `orionekox/file_picker`。
///
/// 真机只多验「SAF 界面实际弹出、用户点了哪个文件」；通道契约、
/// 错误映射、大小校验、取消与权限拒绝全都能在这里判定。
///
/// 测试里必须传 `useDesktopPicker: false`：测试环境 `Platform.isLinux`
/// 恒为 true，不关就会去跑 zenity 并在无显示环境挂住。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('orionekox/file_picker');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  /// 走通道分支的服务实例。
  ///
  /// 必须显式关掉桌面选择器：测试环境 `Platform.isLinux` 恒为 true，
  /// 不关就会去跑 zenity 并在无显示环境挂住 30 秒。
  OxFilePickerService service() =>
      OxFilePickerService(useDesktopPicker: false);

  /// 装一个假的平台实现。
  void installFake(Future<Object?> Function(MethodCall call) handler) {
    messenger.setMockMethodCallHandler(channel, handler);
  }

  /// 造一个临时文件，返回路径。
  Future<File> makeFile(String name, int bytes) async {
    final dir = await Directory.systemTemp.createTemp('picker_test_');
    final f = File('${dir.path}/$name');
    await f.writeAsBytes(List<int>.filled(bytes, 0x41));
    return f;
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
      addTearDown(() => file.parent.delete(recursive: true));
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
        throw PlatformException(code: 'PERMISSION_DENIED', message: '无权限');
      });
      final result = await service().pickFiles();
      expect(result.outcome, OxPickOutcome.permissionDenied);
      expect(result.message, contains('系统设置'));
    });

    test('其它 PlatformException 映射成 error', () async {
      installFake((call) async {
        throw PlatformException(code: 'COPY_FAILED', message: '复制失败');
      });
      final result = await service().pickFiles();
      expect(result.outcome, OxPickOutcome.error);
      expect(result.message, contains('复制失败'));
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
    test('未注册通道时返回 cancelled 并说明原因', () async {
      // 不装 handler：invokeListMethod 抛 MissingPluginException。
      final result = await service().pickFiles();
      expect(result.outcome, OxPickOutcome.cancelled);
      expect(result.message, contains('未注册'));
    });
  });

  group('大小上限', () {
    test('超过 16 MB 拒绝并说明是哪个文件', () async {
      final big = await makeFile('huge.bin', 17 * 1024 * 1024);
      installFake((call) async => <String>[big.path]);
      final result = await service().pickFiles();
      expect(result.outcome, OxPickOutcome.overSizeLimit);
      expect(result.message, contains('huge.bin'));
      expect(result.message, contains('16 MB'));
    });

    test('刚好 16 MB 通过', () async {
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

    test('上限常量是 16 MB', () {
      expect(OxFilePickerService.maxAttachmentBytes, 16 * 1024 * 1024);
    });
  });

  group('文件不存在', () {
    test('路径不存在时字节数为 0 但仍返回选中', () async {
      installFake((call) async => <String>['/nonexistent/ghost.txt']);
      final result = await service().pickFiles();
      expect(result.outcome, OxPickOutcome.selected);
      expect(result.files.first.sizeBytes, 0);
    });
  });

  group('通道名与原生一致', () {
    test('通道名是 orionekox/file_picker', () {
      // 与 OxFilePickerRuntime.CHANNEL 保持一致。
      expect(channel.name, 'orionekox/file_picker');
    });
  });
}
