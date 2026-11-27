import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(OxVaultClient.channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final client = OxPlatformVaultClient(channel: channel, isLinuxOverride: true);
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('Linux 缺少原生通道时报告安装状态', () async {
    final availability = await client.checkAvailability();
    expect(availability.state, OxVaultPlatformState.channelMissing);
    expect(availability.code, 'CHANNEL_MISSING');
  });

  test('Linux 保留含 NUL 或保留前缀的槽位和值', () async {
    const input = {
      'agent:a\u0000b:token': '首\u0000尾',
      '~ox-key:保留前缀': '🗝',
      'provider:p:apiKey': '',
    };
    final stored = <String, Object?>{};
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'isAvailable') return {'ok': true};
      final entries = Map<String, Object?>.from(
        (call.arguments as Map)['entries'],
      );
      if (call.method == 'wrapBatch') {
        expect(entries.keys, everyElement(isNot(contains('\u0000'))));
        stored.addAll(entries);
        expect(
          stored.values.whereType<Uint8List>().single,
          utf8.encode('首\u0000尾'),
        );
        return {
          'ok': true,
          'entries': {for (final key in entries.keys) key: 'ox1:entry'},
        };
      }
      return {
        'ok': true,
        'entries': {
          for (final key in entries.keys)
            key: {
              'status': stored[key] == '' ? 'empty' : 'ok',
              'value': stored[key],
            },
        },
      };
    });
    expect((await client.checkAvailability()).message, '系统钥匙环可用');
    final encrypted = await client.wrapBatch(input);
    expect(encrypted.keys.toSet(), input.keys.toSet());
    expect(encrypted['provider:p:apiKey'], '');
    final restored = await client.unwrapBatch(encrypted);
    expect({
      for (final item in restored.entries) item.key: item.value.value,
    }, input);
    expect(restored['provider:p:apiKey']!.status, OxUnwrapStatus.empty);
  });

  test('系统钥匙环锁定作用于整批；独立损坏只作用于该槽位', () async {
    var locked = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (locked) {
        return {'ok': false, 'code': 'KEYRING_LOCKED', 'error': '系统钥匙环已锁定'};
      }
      return {
        'ok': true,
        'entries': {
          'one': {
            'status': 'ok',
            'value': Uint8List.fromList([0xff]),
          },
          'two': {'status': 'ok', 'value': '仍可读取'},
        },
      };
    });
    const entries = {'one': 'ox1:a', 'two': 'ox1:b'};
    expect((await client.checkAvailability()).code, 'KEYRING_LOCKED');
    await expectLater(
      client.unwrapBatch(entries),
      throwsA(
        isA<OxVaultException>().having((e) => e.code, 'code', 'KEYRING_LOCKED'),
      ),
    );
    locked = false;
    final result = await client.unwrapBatch(entries);
    expect(result['one']!.status, OxUnwrapStatus.corrupted);
    expect(result['two']!.value, '仍可读取');
  });
}
