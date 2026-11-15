import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('原生存储通道与私有目录路径解析测试', () {
    late Directory tempDir;
    late String stateFilePath;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('ox_storage_channel_test_');
      stateFilePath = '${tempDir.path}${Platform.pathSeparator}state.json';
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('orionekox/storage MethodChannel 返回真实 filesDir 且支持路径注入', () async {
      const channel = MethodChannel('orionekox/storage');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        if (call.method == 'getFilesDir') {
          return tempDir.path;
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final queried = await OxPersistenceService.queryNativeFilesDir();
      expect(queried, equals(tempDir.path));

      final injected = await OxPersistenceService.create(
        overrideFilePath: stateFilePath,
      );
      expect(injected.filePath, equals(stateFilePath));
    });
  });
}
