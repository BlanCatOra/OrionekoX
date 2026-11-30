import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class OxNativeWirelessPairing {
  const OxNativeWirelessPairing(this.state);

  final String state;

  static const _channel = MethodChannel('orionekox/wireless_pairing');

  bool get paired => state == 'paired';

  String get label => switch (state) {
    'searching' => '等待系统配对码',
    'code' => '等待输入配对码',
    'pairing' => '正在配对',
    'paired' => '已配对',
    'expired' => '配对已超时',
    'failed' => '配对未完成',
    _ => '未配对',
  };

  static Future<OxNativeWirelessPairing?> status() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    final data = await _invoke<Map<Object?, Object?>>('status');
    if (data == null ||
        data['state'] is! String ||
        data['state'] == 'unsupported')
      return null;
    return OxNativeWirelessPairing(data['state'] as String);
  }

  static Future<String?> start() => _invoke<String>('start');

  static Future<bool> clear() async => await _invoke<bool>('clear') == true;

  static Future<bool> openNotificationSettings() async =>
      await _invoke<bool>('notificationSettings') == true;

  static Future<T?> _invoke<T>(String method) async {
    try {
      return await _channel.invokeMethod<T>(method);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}

enum OxWirelessState {
  off('未开启'),
  notPaired('未配对'),
  unverified('待验证'),
  paired('已配对'),
  connected('已连接');

  const OxWirelessState(this.label);
  final String label;
}

/// 配对客户端返回的校验结果。成功表示对端已经接受本客户端的配对凭据。
class OxPairVerifyResult {
  const OxPairVerifyResult({required this.ok, required this.message});

  final bool ok;
  final String message;
}

typedef OxPairHandshakeVerifier = Future<OxPairVerifyResult> Function({
  required String host,
  required int port,
  required String code,
});

const oxWirelessPairingUnavailable = '本应用当前无法校验 ADB 配对码。';

Future<OxPairVerifyResult> verifyWirelessPairing(
  OxPairHandshakeVerifier? verifier, {
  required String host,
  required int port,
  required String code,
}) async {
  if (verifier == null) {
    return const OxPairVerifyResult(
      ok: false,
      message: oxWirelessPairingUnavailable,
    );
  }
  try {
    return await verifier(host: host, port: port, code: code);
  } catch (_) {
    return const OxPairVerifyResult(ok: false, message: '未收到配对回执，请重新校验。');
  }
}

/// 从用户输入读取配对端口，与当前调试连接使用的端口分别处理。
Uri? parseWirelessPairingTarget(String raw) {
  final value = raw.trim();
  final uri = Uri.tryParse('//$value');
  if (uri == null ||
      uri.host.isEmpty ||
      !uri.hasPort ||
      uri.port < 1 ||
      uri.port > 65535 ||
      uri.userInfo.isNotEmpty ||
      uri.path.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      RegExp(r'\s').hasMatch(value)) {
    return null;
  }
  return uri;
}

class OxWirelessPairingRecord {
  const OxWirelessPairingRecord({
    this.state = OxWirelessState.notPaired,
    this.host = '',
    this.port = 0,
  });

  final OxWirelessState state;
  final String host;
  final int port;

  bool get hasTarget => host.isNotEmpty && port > 0 && port <= 65535;
  bool get hasVerifiedPairing =>
      hasTarget &&
      (state == OxWirelessState.paired || state == OxWirelessState.connected);
  String get target => hasTarget ? Uri(host: host, port: port).authority : '';

  String get note {
    switch (state) {
      case OxWirelessState.connected:
        return '本应用已建立调试连接。';
      case OxWirelessState.paired:
        return '本应用已收到配对回执，当前尚未建立调试连接。';
      case OxWirelessState.unverified:
        return '已保留上次填写的地址，配对状态待验证。';
      case OxWirelessState.off:
        return '系统未开启无线调试。可在开发者选项中开启。';
      case OxWirelessState.notPaired:
        return '还没有配对记录。';
    }
  }

  OxWirelessPairingRecord copyWith({required OxWirelessState state}) =>
      OxWirelessPairingRecord(state: state, host: host, port: port);

  /// 配对回执可以保存，调试连接只在本次运行中有效。
  Map<String, dynamic> toJson() => <String, dynamic>{
    'state': hasVerifiedPairing ? OxWirelessState.paired.name : state.name,
    if (hasVerifiedPairing) 'pairingVerified': true,
    if (hasTarget) 'host': host,
    if (hasTarget) 'port': port,
  };

  factory OxWirelessPairingRecord.fromJson(Map<String, dynamic> json) {
    final rawHost = json['host'];
    final rawPort = json['port'];
    final key = json['state'];
    final state = key is String ? key.trim().toLowerCase() : '';
    if (rawHost is! String ||
        rawHost.trim().isEmpty ||
        rawPort is! int ||
        rawPort <= 0 ||
        rawPort > 65535) {
      return OxWirelessPairingRecord(
        state: state == 'off' ? OxWirelessState.off : OxWirelessState.notPaired,
      );
    }
    final host = rawHost.trim();
    final bracketHost = host.contains(':') && !host.startsWith('[');
    final address = parseWirelessPairingTarget(
      bracketHost ? '[$host]:$rawPort' : '$host:$rawPort',
    );
    if (address == null) return const OxWirelessPairingRecord();
    final verified =
        json['pairingVerified'] == true &&
        (state == 'paired' || state == 'connected');
    return OxWirelessPairingRecord(
      state: switch (state) {
        'off' => OxWirelessState.off,
        _ when verified => OxWirelessState.paired,
        _ => OxWirelessState.unverified,
      },
      host: address.host,
      port: address.port,
    );
  }
}
