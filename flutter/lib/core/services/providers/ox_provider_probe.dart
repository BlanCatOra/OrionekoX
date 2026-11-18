import 'dart:async';
import 'dart:io';

import 'package:orionekox/core/services/providers/ox_provider_registry.dart';

Future<({bool ok, String detail})> probeOxProvider({
  required String protocolId,
  required String endpoint,
  required String apiKey,
  required String authType,
  required String authHeaderName,
  required Map<String, String> customHeaders,
  required Duration timeout,
}) async {
  if (endpoint.trim().isEmpty) {
    return (ok: false, detail: 'API Endpoint 不能为空');
  }

  final sw = Stopwatch()..start();
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final protocol = OxProviderRegistry.resolve(protocolId);
    final uri = protocol.resolveModelsUri(
      baseUrl: endpoint,
      apiKey: apiKey,
      authTypeOverride: authType,
    );
    if ((uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) {
      return (ok: false, detail: 'API Endpoint 格式无效');
    }
    final headers = protocol.buildAuthHeaders(
      apiKey: apiKey,
      headerName: authHeaderName,
      authTypeOverride: authType,
      customHeaders: customHeaders,
    );
    final status = await (() async {
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      headers.forEach((name, value) => request.headers.set(name, value));
      final response = await request.close();
      await response.drain<void>();
      return response.statusCode;
    })().timeout(timeout);
    final ok = status >= 200 && status < 300;
    return (
      ok: ok,
      detail: ok
          ? '连接成功 · HTTP $status · 延迟 ${sw.elapsedMilliseconds}ms'
          : '端点返回异常状态码 HTTP $status',
    );
  } on TimeoutException {
    return (ok: false, detail: '连接超时');
  } on FormatException {
    return (ok: false, detail: 'API Endpoint 格式无效');
  } on Exception {
    return (ok: false, detail: '连接失败，请检查 API Endpoint 和网络设置');
  } finally {
    client.close(force: true);
  }
}
