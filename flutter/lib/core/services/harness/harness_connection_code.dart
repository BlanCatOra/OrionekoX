import 'dart:convert';

typedef OxHarnessConnectionCode = ({String endpoint, String token});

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

bool _isVisibleAscii(String text) =>
    text.isNotEmpty &&
    text.length <= 2048 &&
    text.codeUnits.every((unit) => unit >= 33 && unit <= 126);
