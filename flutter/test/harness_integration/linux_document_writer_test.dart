import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_linux_document_writer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'submits a closed staging file and cleans it when native commit fails',
    () async {
      final dir = await Directory.systemTemp.createTemp('ox-doc-');
      addTearDown(() => dir.delete(recursive: true));
      final target = File('${dir.path}/report.md');
      await target.writeAsString('keep');
      const channel = MethodChannel('orionekox/file_picker');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      late File staged;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'commitPreparedFile');
        final args = Map<String, String>.from(call.arguments as Map);
        expect(args.keys.toSet(), {'path', 'stagedPath'});
        expect(args['path'], target.path);
        staged = File(args['stagedPath']!);
        expect(await staged.readAsBytes(), isEmpty);
        expect(staged.parent.parent.path, dir.path);
        throw PlatformException(code: 'DOCUMENT_WRITE');
      });
      await expectLater(
        OxLinuxDocumentWriter.write(target.path, Uint8List(0)),
        throwsA(isA<PlatformException>()),
      );
      expect(await staged.parent.exists(), isFalse);
      expect(await target.readAsString(), 'keep');
    },
    skip: !Platform.isLinux,
  );
}
