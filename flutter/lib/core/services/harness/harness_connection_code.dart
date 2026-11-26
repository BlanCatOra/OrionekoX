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
    final uri = Uri.tryParse(endpoint);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty ||
        uri.authority.contains('@') ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.port < 1 ||
        uri.port > 65535 ||
        !_isVisibleAscii(endpoint) ||
        !_isVisibleAscii(token)) {
      throw invalid;
    }
    return (endpoint: endpoint, token: token);
  } on FormatException {
    throw invalid;
  }
}

bool _isVisibleAscii(String text) =>
    text.isNotEmpty &&
    text.length <= 2048 &&
    text.codeUnits.every((unit) => unit >= 33 && unit <= 126);
