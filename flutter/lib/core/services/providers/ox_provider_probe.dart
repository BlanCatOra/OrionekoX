import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:orionekox/core/services/providers/ox_provider_registry.dart';

/// 上游端点探测与模型列表拉取结果。
class OxProviderProbeResult {
  const OxProviderProbeResult({
    required this.ok,
    required this.detail,
    this.models = const <String>[],
    this.maxOutputTokens,
    this.outputTokenLimits = const {},
    this.statusCode,
    this.latencyMs = 0,
  });

  final bool ok;
  final String detail;
  final List<String> models;
  final int? maxOutputTokens;
  final Map<String, int> outputTokenLimits;
  final int? statusCode;
  final int latencyMs;
}

/// 解析上游 `/models` 响应体，兼容 OpenAI / DeepSeek / OpenRouter / Anthropic / Gemini / Ollama 格式。
({List<String> models, int? maxOutputTokens}) parseUpstreamModelsPayload(
  String rawBody, {
  String protocolId = 'openai',
}) {
  final catalog = _parseModelCatalog(rawBody, protocolId);
  return (models: catalog.models, maxOutputTokens: catalog.maxOutputTokens);
}

typedef _ModelCatalog = ({
  List<String> models,
  int? maxOutputTokens,
  Map<String, int> outputTokenLimits,
});

_ModelCatalog _parseModelCatalog(String rawBody, String protocolId) {
  const empty = (models: <String>[], maxOutputTokens: null, outputTokenLimits: <String,int>{});
  if (rawBody.trim().isEmpty) {
    return empty;
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(rawBody);
  } on FormatException {
    return empty;
  }
  if (decoded is! Map) {
    return empty;
  }

  final found = <String>[];
  final seen = <String>{};
  final limits = <String, int>{};
  final ambiguous = <String>{};
  int? maxOut;

  void addId(String raw, [Iterable<Object?> candidates = const []]) {
    var id = raw.trim();
    if (id.startsWith('models/')) id = id.substring('models/'.length);
    if (id.isEmpty) return;
    if (seen.add(id)) found.add(id);
    int? selected;
    for (final value in candidates) {
      if (value is! num || !value.isFinite || value <= 0 || value.toInt() != value) continue;
      final count = value.toInt();
      if (maxOut == null || count > maxOut!) maxOut = count;
      selected ??= count;
    }
    if (selected == null || ambiguous.contains(id)) return;
    final previous = limits[id];
    if (previous != null && previous != selected) {
      ambiguous.add(id);
      limits.remove(id);
    } else {
      limits[id] = selected;
    }
  }

  // OpenAI / DeepSeek / OpenRouter / SiliconFlow / Anthropic: { "data": [ { "id": ... } ] }
  final data = decoded['data'];
  if (data is List) {
    for (final item in data) {
      if (item is Map) {
        final id = item['id'];
        final provider = item['top_provider'];
        if (id is String) {
          addId(id, [if (provider is Map) provider['max_completion_tokens'],
            item['max_output_tokens'], item['max_completion_tokens']]);
        }
      } else if (item is String) {
        addId(item);
      }
    }
  }

  // Gemini / Ollama: { "models": [ { "name": "models/...", "outputTokenLimit": ... } ] }
  final models = decoded['models'];
  if (models is List) {
    for (final item in models) {
      if (item is Map) {
        final methods = item['supportedGenerationMethods'];
        if (protocolId == 'gemini' && methods is List && methods.isNotEmpty) {
          final supportsGen = methods.any(
            (m) => m.toString() == 'generateContent',
          );
          if (!supportsGen) continue;
        }
        final name = item['name'] ?? item['id'];
        if (name is String) addId(name, [item['outputTokenLimit'], item['max_output_tokens']]);
      } else if (item is String) {
        addId(item);
      }
    }
  }

  return (models: List<String>.unmodifiable(found), maxOutputTokens: maxOut,
    outputTokenLimits: Map<String, int>.unmodifiable(limits));
}

Future<OxProviderProbeResult> probeOxProviderDetailed({
  required String protocolId,
  required String endpoint,
  required String apiKey,
  required String authType,
  required String authHeaderName,
  required Map<String, String> customHeaders,
  required Duration timeout,
}) async {
  if (endpoint.trim().isEmpty) {
    return const OxProviderProbeResult(
      ok: false,
      detail: 'API Endpoint 不能为空',
    );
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
      return const OxProviderProbeResult(
        ok: false,
        detail: 'API Endpoint 格式无效',
      );
    }
    final headers = protocol.buildAuthHeaders(
      apiKey: apiKey,
      headerName: authHeaderName,
      authTypeOverride: authType,
      customHeaders: customHeaders,
    );
    final result = await (() async {
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      headers.forEach((name, value) => request.headers.set(name, value));
      final response = await request.close();
      final bytes = <int>[];
      const maxBytes = 1024 * 1024; // 1MB 上限防止异常大包撑爆内存
      await for (final chunk in response) {
        if (bytes.length < maxBytes) {
          final take = (maxBytes - bytes.length).clamp(0, chunk.length);
          bytes.addAll(chunk.sublist(0, take));
        }
      }
      final bodyStr = utf8.decode(bytes, allowMalformed: true);
      return (status: response.statusCode, body: bodyStr);
    })().timeout(timeout);

    final ok = result.status >= 200 && result.status < 300;
    final parsed = ok
        ? _parseModelCatalog(result.body, protocol.id)
        : (models: const <String>[], maxOutputTokens: null, outputTokenLimits: const <String,int>{});
    final latency = sw.elapsedMilliseconds;
    final modelSuffix = parsed.models.isNotEmpty
        ? ' · 发现 ${parsed.models.length} 个模型'
        : '';
    return OxProviderProbeResult(
      ok: ok,
      detail: ok
          ? '连接成功 · HTTP ${result.status} · ${latency}ms$modelSuffix'
          : '端点返回异常状态码 HTTP ${result.status}',
      models: parsed.models,
      maxOutputTokens: parsed.maxOutputTokens,
      outputTokenLimits: parsed.outputTokenLimits,
      statusCode: result.status,
      latencyMs: latency,
    );
  } on TimeoutException {
    return const OxProviderProbeResult(ok: false, detail: '连接超时');
  } on FormatException {
    return const OxProviderProbeResult(ok: false, detail: 'API Endpoint 格式无效');
  } on Exception {
    return const OxProviderProbeResult(
      ok: false,
      detail: '连接失败，请检查 API Endpoint 和网络设置',
    );
  } finally {
    client.close(force: true);
  }
}

Future<({bool ok, String detail})> probeOxProvider({
  required String protocolId,
  required String endpoint,
  required String apiKey,
  required String authType,
  required String authHeaderName,
  required Map<String, String> customHeaders,
  required Duration timeout,
}) async {
  final detailed = await probeOxProviderDetailed(
    protocolId: protocolId,
    endpoint: endpoint,
    apiKey: apiKey,
    authType: authType,
    authHeaderName: authHeaderName,
    customHeaders: customHeaders,
    timeout: timeout,
  );
  return (ok: detailed.ok, detail: detailed.detail);
}
