import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/terminal_features/ox_container_exchange.dart';
import 'package:orionekox/core/services/terminal_features/ox_terminal_history_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('系统选取取消不写台账，实际收到的文件名和字节数在冷启动后保留', () async {
    final dir = await Directory.systemTemp.createTemp('ox-exchange-');
    addTearDown(() => dir.delete(recursive: true));
    final storage = OxPersistenceService(filePath: '${dir.path}/state.json');
    final providers = OxAppProviders(persistence: storage);
    addTearDown(providers.dispose);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late Completer<Object?> pending;
    String? lastMethod;
    messenger.setMockMethodCallHandler(OxContainerExchange.channel, (call) {
      lastMethod = call.method;
      pending = Completer<Object?>();
      return pending.future;
    });
    addTearDown(
      () =>
          messenger.setMockMethodCallHandler(OxContainerExchange.channel, null),
    );

    final cancelled = providers.transferContainerFile();
    await Future<void>.delayed(Duration.zero);
    expect(providers.transferringContainerFile, isTrue);
    await expectLater(
      providers.transferContainerFile(sourceName: '另一个文件'),
      throwsStateError,
    );
    expect(lastMethod, 'importUbuntuFile');
    pending.complete(null);
    expect(await cancelled, isNull);
    expect(providers.transferStore.records, isEmpty);

    final saved = providers.transferContainerFile(sourceName: '索引.bin');
    await Future<void>.delayed(Duration.zero);
    expect(lastMethod, 'exportUbuntuFile');
    pending.complete({'name': '索引.bin', 'bytes': 65804});
    final record = await saved;
    expect(record?.direction, OxTransferDirection.download);
    expect(record?.bytes, 65804);
    expect(providers.transferringContainerFile, isFalse);
    final restored = OxTransferStore()
      ..restore(Map<String, dynamic>.from(storage.loadSync()['transferStore']));
    expect(restored.records.single.name, '索引.bin');
  });
}
