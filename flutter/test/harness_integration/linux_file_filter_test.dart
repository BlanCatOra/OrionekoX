import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/backup/ox_java_memory_files.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('zenity 用逐字母大小写规则选择 ZIP 和图片', () {
    expect(
      OxFilePickerService.archiveFilter,
      '--file-filter=ZIP | *.[zZ][iI][pP]',
    );
    expect(
      OxFilePickerService.imageFilter,
      '--file-filter=Images | *.[pP][nN][gG] *.[jJ][pP][gG] '
      '*.[jJ][pP][eE][gG] *.[gG][iI][fF] *.[wW][eE][bB][pP] *.[bB][mM][pP]',
    );
  });

  test('Linux 旧版记忆按内容读取混合大小写归档并拒绝截断文件', () async {
    final dir = await Directory.systemTemp.createTemp('ox-picker-');
    addTearDown(() => dir.delete(recursive: true));
    final bytes = await File('test/fixtures/java_memory_backup.zip')
        .readAsBytes();
    const channel = MethodChannel('orionekox/file_picker');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late File selected;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'pickFiles');
      expect(call.arguments['extensions'], ['zip']);
      return [selected.path];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    for (final suffix in ['zip', 'ZIP', 'ZiP']) {
      selected = File('${dir.path}/记忆.$suffix');
      await selected.writeAsBytes(bytes);
      expect((await OxJavaMemoryFiles.pick(false))!.records, hasLength(4));
    }
    await selected.writeAsBytes(bytes.sublist(0, bytes.length ~/ 2));
    await expectLater(
      OxJavaMemoryFiles.pick(false),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('ZIP'),
        ),
      ),
    );
  }, skip: !Platform.isLinux);
}
