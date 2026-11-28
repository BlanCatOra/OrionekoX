part of 'harness_transport.dart';

extension OxHarnessPairingTransport on OxHarnessTransport {
  static final _code = RegExp(r'^[0-9]{6}$');
  static final _deviceId = RegExp(r'^oxd_[0-9a-f]{16}$');
  static final _deviceToken = RegExp(r'^oxdt_[A-Za-z0-9_-]{43}$');
  // 与 Host 的 str.strip() / str.isprintable() 对齐。名称内部允许普通空格。
  static final _outerSpace = RegExp(
    r'^[\p{Z}\u0009-\u000d\u001c-\u001f\u0085]+|[\p{Z}\u0009-\u000d\u001c-\u001f\u0085]+$',
    unicode: true,
  );
  static final _nonPrintable = RegExp(r'(?! )[\p{C}\p{Z}]', unicode: true);

  Future<({String id, String name, String token})> redeemPairing(
    String endpoint, {
    required String code,
    required String name,
    required OxHarnessCall call,
  }) async {
    call.throwIfCancelled();
    if (code.length != 6 || !_code.hasMatch(code)) {
      throw OxHarnessException('请输入 6 位数字配对码。');
    }
    final deviceName = name.replaceAll(_outerSpace, '');
    if (deviceName.isEmpty ||
        deviceName.runes.take(65).length > 64 ||
        _nonPrintable.hasMatch(deviceName)) {
      throw OxHarnessException('设备名称需要 1 至 64 个可显示字符。');
    }
    final uri = parseOxRemoteHarnessEndpoint(
      endpoint.trim(),
      allowBareHost: true,
    );
    if (uri == null) throw OxHarnessException('请输入有效的远端 Host 地址。');
    final config = OxHarnessConnectionConfig(
      harness: '',
      endpoint: uri.toString(),
      authType: 'none',
    );
    const maximumWait = Duration(seconds: 15);
    final timeout = requestReadTimeout < maximumWait
        ? requestReadTimeout
        : maximumWait;
    final client = HttpClient()
      ..connectionTimeout = connectTimeout < timeout ? connectTimeout : timeout;

    Future<({String id, String name, String token})> exchange() async {
      final response = await _open(
        client,
        config,
        '/v1/pairing/redeem',
        'POST',
        timeout,
        body: {'code': code, 'name': deviceName},
        call: call,
        followRedirects: false,
      );
      final status = response.statusCode;
      if (status != HttpStatus.created) {
        if (status == HttpStatus.forbidden &&
            response.headers.contentType?.mimeType == 'application/json') {
          Object? problem;
          try {
            problem = jsonDecode(
              await _readAll(
                response,
                timeout,
                call: call,
                maxBytes: 4096,
                strict: true,
              ),
            );
          } on Exception {
            call.throwIfCancelled();
          }
          if (problem case {'code': 'tailscale_identity_required'}) {
            throw OxHarnessException('请用 Tailscale 账号连接到可访问这台电脑的网络后再配对。');
          }
        }
        throw OxHarnessException(switch (status) {
          400 => '主机未接受配对信息，请检查配对码和设备名称。',
          403 => '配对码不可用，请从主机获取新码。',
          404 || 405 => '此 Host 尚未提供设备配对，请更新主机。',
          503 => '主机暂时无法保存设备配对，请稍后重试。',
          >= 300 && < 400 => '主机返回重定向，请核对配对地址。',
          _ => '主机未完成设备配对（HTTP $status）。',
        });
      }
      final raw = await _readAll(
        response,
        timeout,
        call: call,
        maxBytes: 4096,
        strict: true,
        sizeError: '主机返回的配对信息过大。',
      );
      final data = jsonDecode(raw);
      if (data
          case {
            'ok': true,
            'device': {'id': String id, 'name': String returnedName},
            'token': String token,
          }
          when returnedName == deviceName &&
              _deviceId.hasMatch(id) &&
              _deviceToken.hasMatch(token)) {
        return (id: id, name: returnedName, token: token);
      }
      throw const FormatException();
    }

    try {
      final receipt = await exchange().timeout(timeout);
      call.throwIfCancelled();
      return receipt;
    } on OxHarnessException {
      call.throwIfCancelled();
      rethrow;
    } on TimeoutException {
      call.throwIfCancelled();
      throw OxHarnessException('配对请求超时，请在主机上确认配对状态。');
    } on HandshakeException {
      call.throwIfCancelled();
      throw OxHarnessException('无法建立 HTTPS 连接，请核对主机地址和证书。');
    } on FormatException {
      call.throwIfCancelled();
      throw OxHarnessException('主机返回的配对信息无效。');
    } catch (_) {
      call.throwIfCancelled();
      throw OxHarnessException('无法连接配对主机，请检查地址和网络。');
    } finally {
      client.close(force: true);
    }
  }
}
