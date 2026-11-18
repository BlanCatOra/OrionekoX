import 'dart:async';
import 'dart:convert';

import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';

/// 模拟设备绑定密钥的确定性测试替身：支持切换密钥标签以复现同机恢复与跨设备密文不匹配。
class SyntheticKeyedVault implements OxVaultClient {
  SyntheticKeyedVault({this.deviceKeyId = 'device_a'});

  String deviceKeyId;
  bool failWrap = false;
  bool failUnwrap = false;
  Completer<void>? wrapGate;
  Completer<void>? wrapStarted;

  String encodeForCurrentDevice(String plaintext) {
    final payload = jsonEncode(<String, String>{
      'k': deviceKeyId,
      'v': plaintext,
    });
    return 'ox1:${base64Encode(utf8.encode(payload))}';
  }

  @override
  Future<Map<String, String>> wrapBatch(Map<String, String> entries) async {
    wrapStarted?.complete();
    wrapStarted = null;
    if (wrapGate != null) {
      await wrapGate!.future;
    }
    if (failWrap) {
      throw const OxVaultException(
        'Synthetic keystore wrap failure',
        code: 'WRAP_FAILED',
      );
    }
    return <String, String>{
      for (final e in entries.entries)
        e.key: e.value.isEmpty ? '' : encodeForCurrentDevice(e.value),
    };
  }

  @override
  Future<Map<String, OxUnwrapItem>> unwrapBatch(
    Map<String, String> entries,
  ) async {
    if (failUnwrap) {
      throw const OxVaultException(
        'Synthetic keystore unwrap failure',
        code: 'KEYSTORE_UNAVAILABLE',
      );
    }
    final out = <String, OxUnwrapItem>{};
    for (final e in entries.entries) {
      final raw = e.value;
      if (raw.isEmpty) {
        out[e.key] = const OxUnwrapItem(status: OxUnwrapStatus.empty);
        continue;
      }
      if (!isOxVaultWrapped(raw)) {
        out[e.key] = OxUnwrapItem(status: OxUnwrapStatus.plaintext, value: raw);
        continue;
      }
      try {
        final decodedJson = utf8.decode(
          base64Decode(raw.substring(oxVaultPrefix.length)),
        );
        final map = jsonDecode(decodedJson) as Map<String, dynamic>;
        if (map['k'] != deviceKeyId) {
          out[e.key] = const OxUnwrapItem(
            status: OxUnwrapStatus.corrupted,
            error: 'AEADBadTagException: key mismatch',
          );
        } else {
          out[e.key] = OxUnwrapItem(
            status: OxUnwrapStatus.ok,
            value: map['v']?.toString() ?? '',
          );
        }
      } catch (err) {
        out[e.key] = OxUnwrapItem(
          status: OxUnwrapStatus.corrupted,
          error: 'Corrupted payload: $err',
        );
      }
    }
    return out;
  }
}
