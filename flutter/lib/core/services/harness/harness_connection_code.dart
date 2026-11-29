import 'dart:convert';
import 'dart:io';

import 'harness_private_address.dart';

typedef OxHarnessConnectionCode = ({String endpoint, String token});
typedef OxHarnessPairingInvite = ({String endpoint, String code});

const oxHarnessPairingInvitePrefix = 'oxp1:';
final _pairingDigits = RegExp(r'^[0-9]{6}$');
const _invalidInvite = FormatException('配对邀请无效，请从电脑重新复制。');

String encodeOxHarnessPairingInvite(OxHarnessPairingInvite invite) {
  final json = <String, String>{
    'endpoint': invite.endpoint,
    'code': invite.code,
  };
  _readPairingInvite(json);
  return oxHarnessPairingInvitePrefix +
      base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
}

OxHarnessPairingInvite parseOxHarnessPairingInvite(String text) {
  final invite = text.trim();
  if (!invite.startsWith(oxHarnessPairingInvitePrefix) ||
      invite.length > 4096) {
    throw _invalidInvite;
  }
  try {
    final data = base64Url.decode(
      base64Url.normalize(
        invite.substring(oxHarnessPairingInvitePrefix.length),
      ),
    );
    return _readPairingInvite(jsonDecode(utf8.decode(data)));
  } on FormatException {
    throw _invalidInvite;
  }
}

OxHarnessPairingInvite _readPairingInvite(Object? json) {
  if (json case {'endpoint': final String endpoint, 'code': final String code}
      when (json as Map).length == 2 &&
          parseOxRemoteHarnessEndpoint(endpoint) != null &&
          code.length == 6 &&
          _pairingDigits.hasMatch(code)) {
    return (endpoint: endpoint, code: code);
  }
  throw _invalidInvite;
}

OxHarnessConnectionCode parseOxHarnessConnectionCode(String text) {
  const prefix = 'oxh1:';
  const invalid = FormatException('连接码无效，请重新从电脑复制。');
  final code = text.trim();
  if (!code.startsWith(prefix) || code.length > 8192) throw invalid;
  try {
    final data = base64Url.decode(
      base64Url.normalize(code.substring(prefix.length)),
    );
    final value = jsonDecode(utf8.decode(data));
    if (value is! Map ||
        value['endpoint'] is! String ||
        value['token'] is! String) {
      throw invalid;
    }
    final endpoint = value['endpoint'] as String;
    final token = value['token'] as String;
    if (parseOxRemoteHarnessEndpoint(endpoint) == null ||
        !_isVisibleAscii(token)) {
      throw invalid;
    }
    return (endpoint: endpoint, token: token);
  } on FormatException {
    throw invalid;
  }
}

/// 解析远端 Host 地址。手动输入可省略协议，连接码须自带协议。
Uri? parseOxRemoteHarnessEndpoint(
  String address, {
  bool allowBareHost = false,
}) {
  if (!_isVisibleAscii(address) || address.contains(r'\')) return null;
  final hasScheme = RegExp(r'^[A-Za-z][A-Za-z0-9+.-]*:/').hasMatch(address);
  final uri = Uri.tryParse(
    allowBareHost && !hasScheme ? 'http://$address' : address,
  );
  try {
    if (uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty &&
        !uri.authority.contains('@') &&
        !uri.hasQuery &&
        !uri.hasFragment &&
        uri.port >= 1 &&
        uri.port <= 65535) {
      return uri;
    }
  } on FormatException {
    // 无法转换的端口同样交由调用方提示地址无效。
  }
  return null;
}

/// 配对路线以 HTTPS 或字面私有 IP 地址访问。
String? oxHarnessPairedRouteEndpoint(String input) {
  final uri = parseOxRemoteHarnessEndpoint(
    input.trim().replaceFirst(RegExp(r'/+$'), ''),
    allowBareHost: true,
  );
  if (uri == null) return null;
  if (uri.scheme == 'http') {
    final address = InternetAddress.tryParse(uri.host);
    if (address == null || !(address.isLoopback || isOxPrivateHarnessAddress(address))) {
      return null;
    }
  }
  return '${uri.origin}${uri.path}';
}

bool _isVisibleAscii(String text) =>
    text.isNotEmpty &&
    text.length <= 2048 &&
    text.codeUnits.every((unit) => unit >= 33 && unit <= 126);
