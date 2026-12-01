import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:orionekox/core/services/providers/ox_provider_model_info.dart';
import 'package:orionekox/core/services/providers/ox_provider_registry.dart';

/// 上游端点探测与模型列表拉取结果。
class OxProviderProbeResult {
  const OxProviderProbeResult({
    required this.ok,
    required this.detail,
    this.models = const <String>[],
    this.maxOutputTokens,
    this.outputTokenLimits = const {},
    this.modelInfo = const {},
    this.statusCode,
    this.latencyMs = 0,
  });

  final bool ok;
  final String detail;
  final List<String> models;
  final int? maxOutputTokens;
  final Map<String, int> outputTokenLimits;
  final Map<String, OxProviderModelInfo> modelInfo;
  final int? statusCode;
  final int latencyMs;
}

/// 解析上游 `/models` 响应体，兼容 OpenAI / DeepSeek / OpenRouter / Anthropic / Gemini / Ollama 格式。
({List<String> models, int? maxOutputTokens}) parseUpstreamModelsPayload(
  String rawBody, {
  String protocolId = 'openai',
}) {
  final catalog = _ModelCatalog();
  try {
    catalog.addPage(jsonDecode(rawBody), protocolId);
  } on FormatException {
    return (models: const <String>[], maxOutputTokens: null);
  }
  return (
    models: List.unmodifiable(catalog.found),
    maxOutputTokens: catalog.maxOut,
  );
}

class _ModelCatalog {
  final found = <String>[];
  final seen = <String>{};
  final limits = <String, int>{};
  final ambiguous = <String>{};
  final entries = <String, Map>{};
  int? maxOut;

  void addId(
    String raw, {
    Map? record,
    Iterable<Object?> candidates = const [],
  }) {
    var id = raw.trim();
    if (id.startsWith('models/')) id = id.substring('models/'.length);
    if (id.isEmpty) return;
    if (seen.add(id)) found.add(id);
    if (record != null) entries.putIfAbsent(id, () => record);
    int? selected;
    for (final value in candidates) {
      final count = OxProviderModelInfo.positiveInteger(value);
      if (count == null) continue;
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

  Map<String, OxProviderModelInfo> get modelInfo => {
    for (final entry in entries.entries)
      entry.key: _readInfo(entry.value, limits[entry.key]),
  };

  static OxProviderModelInfo _readInfo(Map row, int? outputTokens) {
    final caps = row['capabilities'];
    final capabilities = caps is Map ? caps : const {};
    final architecture = row['architecture'];
    final arch = architecture is Map ? architecture : const {};
    final inputs = OxProviderModelInfo.stringList(
      arch['input_modalities'] ?? row['input_modalities'],
    );
    final outputs = OxProviderModelInfo.stringList(
      arch['output_modalities'] ?? row['output_modalities'],
    );
    final params = OxProviderModelInfo.stringList(row['supported_parameters']);
    final effort = capabilities['effort'];
    final thinkingData = capabilities['thinking'];
    final modes = thinkingData is Map ? thinkingData['types'] : null;
    final thinking =
        _supports(thinkingData) ??
        _supports(row['thinking']) ??
        _supports(row['supports_thinking']) ??
        (params == null
            ? null
            : params.any(
                const {
                  'reasoning',
                  'reasoning_effort',
                  'include_reasoning',
                }.contains,
              ));
    final declaredLevels = OxProviderModelInfo.stringList(
      row['supported_reasoning_efforts'] ?? row['reasoning_efforts'],
    );
    final levels =
        declaredLevels ??
        (effort is Map
            ? [
                if (modes is Map && _supports(modes['disabled']) == true)
                  'none',
                for (final level in const [
                  'minimal',
                  'low',
                  'medium',
                  'high',
                  'xhigh',
                  'max',
                ])
                  if (_supports(effort[level]) == true) level,
              ]
            : null);
    final name =
        row['display_name'] ??
        row['displayName'] ??
        (row['id'] is String ? row['name'] : null);
    final top = row['top_provider'];
    return OxProviderModelInfo(
      name: name is String && name.trim().isNotEmpty ? name.trim() : null,
      contextTokens: OxProviderModelInfo.positiveInteger(
        row['context_length'] ??
            row['context_window'] ??
            row['inputTokenLimit'] ??
            row['max_input_tokens'] ??
            (top is Map ? top['context_length'] : null),
      ),
      outputTokens: outputTokens,
      tools:
          _supports(capabilities['tools']) ??
          _supports(capabilities['tool_calling']) ??
          _supports(row['supports_tools']) ??
          (params == null ? null : params.contains('tools')),
      vision:
          _supports(capabilities['image_input']) ??
          _supports(capabilities['vision']) ??
          _supports(row['supports_vision']) ??
          (inputs == null ? null : inputs.contains('image')),
      thinking: thinking,
      thinkingLevels: levels,
      inputModalities: inputs,
      outputModalities: outputs,
      voiceIds: OxProviderModelInfo.readVoiceIds(capabilities['voices'] ?? row['voices']),
    );
  }

  static bool? _supports(Object? value) {
    if (value is Map) value = value['supported'];
    return value is bool ? value : null;
  }

  Map addPage(Object? decoded, String protocolId, {bool includeAllModels = false}) {
    if (decoded is! Map ||
        decoded['error'] != null ||
        decoded['data'] is! List && decoded['models'] is! List) {
      throw const FormatException('未取得模型清单，请核对 Base URL 和协议。');
    }

    // OpenAI / DeepSeek / OpenRouter / SiliconFlow / Anthropic: { "data": [ { "id": ... } ] }
    final data = decoded['data'];
    if (data is List) {
      for (final item in data) {
        if (item is Map) {
          final id = item['id'];
          final provider = item['top_provider'];
          if (id is String) {
            addId(
              id,
              record: item,
              candidates: [
                if (provider is Map) provider['max_completion_tokens'],
                item['max_output_tokens'],
                item['max_completion_tokens'],
                if (protocolId == 'anthropic') item['max_tokens'],
              ],
            );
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
          if (!includeAllModels && protocolId == 'gemini' &&
              methods is List && methods.isNotEmpty) {
            final supportsGen = methods.any(
              (m) => m.toString() == 'generateContent',
            );
            if (!supportsGen) continue;
          }
          final name = item['name'] ?? item['id'];
          if (name is String) {
            addId(
              name,
              record: item,
              candidates: [item['outputTokenLimit'], item['max_output_tokens']],
            );
          }
        } else if (item is String) {
          addId(item);
        }
      }
    }

    return decoded;
  }
}

class OxProviderProbe {
  final _client = HttpClient();

  void cancel() => _client.close(force: true);

  Future<OxProviderProbeResult> run({
    required String protocolId,
    required String endpoint,
    required String apiKey,
    required String authType,
    required String authHeaderName,
    required Map<String, String> customHeaders,
    required Duration timeout,
    bool includeAllModels = false,
  }) async {
    final elapsed = Stopwatch()..start();
    _client.connectionTimeout = timeout;
    int? status;
    try {
      if (endpoint.trim().isEmpty) {
        return const OxProviderProbeResult(
          ok: false,
          detail: '请填写 API Endpoint',
        );
      }
      final protocol = OxProviderRegistry.resolve(protocolId);
      final base = protocol.resolveModelsUri(
        baseUrl: endpoint,
        apiKey: apiKey,
        authTypeOverride: authType,
      );
      if ((base.scheme != 'http' && base.scheme != 'https') ||
          base.host.isEmpty) {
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
      return await (() async {
        final catalog = _ModelCatalog();
        var next = base;
        var remaining = 8 * 1024 * 1024;
        final cursors = <String>{};
        while (true) {
          final request = await _client.getUrl(next);
          request.followRedirects = false;
          headers.forEach(request.headers.set);
          final response = await request.close();
          final code = response.statusCode;
          status = code;
          if (code < 200 || code >= 300) {
            return OxProviderProbeResult(
              ok: false,
              detail: '端点返回异常状态码 HTTP $code',
              statusCode: code,
            );
          }
          final bytes = BytesBuilder(copy: false);
          await for (final part in response) {
            remaining -= part.length;
            if (remaining < 0) throw const FormatException('上游模型清单超过 8 MiB。');
            bytes.add(part);
          }
          Object? payload;
          try {
            payload = jsonDecode(utf8.decode(bytes.takeBytes()));
          } on FormatException {
            throw const FormatException('无法读取模型清单 JSON，请核对 Base URL。');
          }
          final page = catalog.addPage(
            payload, protocol.id, includeAllModels: includeAllModels,
          );
          final Object? cursor;
          final String key;
          if (protocol.id == 'gemini' &&
              page['nextPageToken'] != null &&
              page['nextPageToken'] != '') {
            cursor = page['nextPageToken'];
            key = 'pageToken';
          } else if (protocol.id == 'anthropic' && page['has_more'] == true) {
            cursor = page['last_id'];
            key = 'after_id';
          } else {
            break;
          }
          if (cursor is! String ||
              cursor.trim().isEmpty ||
              cursor.length > 8192 ||
              !cursors.add(cursor) ||
              cursors.length >= 128) {
            throw const FormatException('上游模型清单分页异常，请重试。');
          }
          next = base.replace(
            queryParameters: {...base.queryParametersAll, key: cursor},
          );
        }
        final ms = elapsed.elapsedMilliseconds;
        final count = catalog.found.length;
        return OxProviderProbeResult(
          ok: true,
          detail:
              '连接成功 · HTTP $status · ${ms}ms · ${count == 0 ? '当前没有可选模型' : '发现 $count 个模型'}',
          models: List.unmodifiable(catalog.found),
          maxOutputTokens: catalog.maxOut,
          outputTokenLimits: Map.unmodifiable(catalog.limits),
          modelInfo: Map.unmodifiable(catalog.modelInfo),
          statusCode: status,
          latencyMs: ms,
        );
      })().timeout(timeout);
    } on TimeoutException {
      return const OxProviderProbeResult(ok: false, detail: '连接超时');
    } on FormatException catch (e) {
      return OxProviderProbeResult(
        ok: false,
        detail: status == null ? 'API Endpoint 格式无效' : e.message,
        statusCode: status,
      );
    } on Exception {
      return const OxProviderProbeResult(
        ok: false,
        detail: '连接失败，请检查 API Endpoint 和网络设置',
      );
    } finally {
      _client.close(force: true);
    }
  }
}

Future<OxProviderProbeResult> probeOxProviderDetailed({
  required String protocolId,
  required String endpoint,
  required String apiKey,
  required String authType,
  required String authHeaderName,
  required Map<String, String> customHeaders,
  required Duration timeout,
}) => OxProviderProbe().run(
  protocolId: protocolId,
  endpoint: endpoint,
  apiKey: apiKey,
  authType: authType,
  authHeaderName: authHeaderName,
  customHeaders: customHeaders,
  timeout: timeout,
);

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
