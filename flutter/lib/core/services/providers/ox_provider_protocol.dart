/// Provider 协议契约。
///
/// 每个协议实现负责拼接请求地址、构造请求体、解析流式事件与非流式响应、
/// 构造鉴权请求头，不耦合底层 HTTP 客户端。
library;

import 'dart:convert';

import 'ox_provider_usage.dart';
export 'ox_provider_usage.dart';

const oxEagerToolsForSearch = {
  'ask_user_question',
  'memory_search',
  'skill_read',
  'workspace_list',
  'workspace_search',
  'workspace_read',
};

/// 一次完整工具调用。
class OxProviderToolCall {
  const OxProviderToolCall({
    required this.id,
    required this.name,
    this.arguments = '{}',
  });

  /// 服务端给出的调用标识，用于配对工具执行结果。
  final String id;

  /// 工具函数名。
  final String name;

  /// 参数 JSON 字符串。
  final String arguments;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'type': 'function',
    'function': <String, dynamic>{'name': name, 'arguments': arguments},
  };
}

/// 一条流式工具调用增量。
class OxProviderToolCallDelta {
  const OxProviderToolCallDelta({
    required this.index,
    this.hasExplicitIndex = true,
    this.id = '',
    this.name = '',
    this.arguments = '',
    this.replaceArguments = false,
  });

  /// 本轮工具调用槽位序号。
  final int index;

  /// 服务端事件是否携带显式槽位索引。
  final bool hasExplicitIndex;

  /// 调用标识；分片协议通常在首片或完成事件携带。
  final String id;

  /// 工具名；分片协议通常在首片或完成事件携带。
  final String name;

  /// 参数 JSON 片段或完整 JSON 字符串。
  final String arguments;

  /// 为 true 时以 [arguments] 覆盖已累积片段，避免完成事件重复拼接。
  final bool replaceArguments;
}

/// 单条流式内容块增量，用于按服务端 `index` 或分片顺序拼装完整区块并原样回放。
class OxProviderContentBlockDelta {
  const OxProviderContentBlockDelta({
    required this.index,
    this.hasExplicitIndex = true,
    required this.type,
    this.text = '',
    this.thinking = '',
    this.signature = '',
    this.data = '',
    this.id = '',
    this.hasExplicitId = false,
    this.name = '',
    this.arguments = '',
    this.replaceArguments = false,
    this.hasTextField = false,
    this.serverBlock,
  });

  /// 内容块在响应中的槽位序号。
  final int index;

  /// 服务端事件是否携带显式槽位索引（如 Anthropic `index`）。
  final bool hasExplicitIndex;

  /// 块类型：`thinking`、`redacted_thinking`、`text`、`tool_use`。
  final String type;

  /// `text` 块文本增量。
  final String text;

  /// `thinking` 块思考增量。
  final String thinking;

  /// 签名增量或完整签名（Anthropic `signature` / Gemini `thoughtSignature`）。
  final String signature;

  /// Anthropic `redacted_thinking` 加密数据。
  final String data;

  /// 工具调用标识。
  final String id;

  /// 服务端原始负载是否显式提供了调用标识。
  final bool hasExplicitId;

  /// 工具函数名。
  final String name;

  /// 工具参数片段或完整 JSON 字符串。
  final String arguments;

  /// 为 true 时以 [arguments] 覆盖已累积片段。
  final bool replaceArguments;

  /// 原始块是否显式包含 `text` 字段。
  final bool hasTextField;

  /// 服务商执行的内容块，可供该协议续轮原样回放。
  final Map<String, dynamic>? serverBlock;
}

typedef OxProviderResponseBoundary = ({
  Map<String, dynamic> response,
  bool completed,
  bool streamed,
});

/// 单条流式事件或响应解析结果。
class OxProviderStreamEvent {
  const OxProviderStreamEvent({
    this.text = '',
    this.thinking = '',
    this.toolCalls = const <OxProviderToolCallDelta>[],
    this.contentBlocks = const <OxProviderContentBlockDelta>[],
    this.error = '',
    this.usage,
    this.responseBoundary,
  });

  /// 正文增量。
  final String text;

  /// 思考/推理增量。
  final String thinking;

  /// 工具调用增量列表。
  final List<OxProviderToolCallDelta> toolCalls;

  /// 内容块增量列表，供续轮回放保留签名与块顺序。
  final List<OxProviderContentBlockDelta> contentBlocks;

  /// 流内错误消息；非空表示服务端返回了协议级错误事件。
  final String error;
  final OxProviderUsage? usage;
  final OxProviderResponseBoundary? responseBoundary;

  static OxProviderStreamEvent? withUsage(
    OxProviderStreamEvent? content,
    OxProviderUsage? usage,
  ) {
    if (usage == null) return content;
    if (content == null) return OxProviderStreamEvent(usage: usage);
    return OxProviderStreamEvent(
      text: content.text,
      thinking: content.thinking,
      toolCalls: content.toolCalls,
      contentBlocks: content.contentBlocks,
      error: content.error,
      usage: usage,
      responseBoundary: content.responseBoundary,
    );
  }

  bool get isEmpty =>
      text.isEmpty &&
      thinking.isEmpty &&
      toolCalls.isEmpty &&
      contentBlocks.isEmpty &&
      error.isEmpty && usage == null && responseBoundary == null;
}

/// 一次对话结果。
class OxProviderChatResult {
  const OxProviderChatResult({
    this.content = '',
    this.thinking = '',
    this.toolCalls = const <OxProviderToolCall>[],
  });

  /// 正文。
  final String content;

  /// 思考文本。
  final String thinking;

  /// 工具调用列表。
  final List<OxProviderToolCall> toolCalls;

  /// 是否只有工具调用没有正文。
  bool get toolOnly => content.isEmpty && toolCalls.isNotEmpty;
}

/// 鉴权方式。
enum OxProviderAuthType {
  /// `Authorization: Bearer <key>`
  bearer('bearer'),

  /// 请求头鉴权，如 `x-api-key`、`x-goog-api-key` 或自定义头名。
  header('header'),

  /// 查询参数 `?key=`
  query('query'),

  /// 自定义请求头映射，支持 `{key}` 占位符。
  custom('custom'),

  /// 不附带凭据鉴权头。
  none('none');

  const OxProviderAuthType(this.key);

  final String key;

  static OxProviderAuthType fromKey(String? key) {
    final normalized = (key ?? '').trim().toLowerCase();
    for (final t in OxProviderAuthType.values) {
      if (t.key == normalized) return t;
    }
    return OxProviderAuthType.bearer;
  }
}

class OxAgentSamplingSupport {
  const OxAgentSamplingSupport({
    this.minimumTopP,
    this.topK = false,
    this.temperatureExcludesTopP = false,
  });

  final double? minimumTopP;
  final bool topK;
  final bool temperatureExcludesTopP;

  bool acceptsTopP(double? value) =>
      value != null && minimumTopP != null && value >= minimumTopP! && value <= 1;
}

/// 协议请求高级参数，对应已有配置模型与生成参数字段。
class OxProviderRequestOptions {
  const OxProviderRequestOptions({
    this.temperature,
    this.topP,
    this.topK,
    this.maxTokens,
    this.presencePenalty,
    this.frequencyPenalty,
    this.seed,
    this.stop = const <String>[],
    this.reasoningEffort = 'auto',
    this.reasoningBudget,
    this.includeThoughts = false,
    this.toolChoice = 'auto',
    this.parallelToolCalls = true,
    this.nativeToolSearch = false,
    this.responsesToolSearch = false,
    this.extraBody = '',
  });

  final double? temperature;
  final double? topP;
  final int? topK;
  final int? maxTokens;
  final double? presencePenalty;
  final double? frequencyPenalty;
  final int? seed;
  final List<String> stop;
  final String reasoningEffort;
  final int? reasoningBudget;
  final bool includeThoughts;
  final String toolChoice;
  final bool parallelToolCalls;
  final bool nativeToolSearch;
  final bool responsesToolSearch;
  final String extraBody;

  bool get requestsStructuredOutput {
    final extra = decodeExtraBody();
    bool jsonFormat(Object? value) =>
        value is Map &&
        const {'json_schema', 'json_object'}.contains(value['type']);
    final text = extra['text'];
    final output = extra['output_config'];
    final generation = extra['generationConfig'] ?? extra['generation_config'];
    return jsonFormat(extra['response_format']) ||
        text is Map && jsonFormat(text['format']) ||
        output is Map && jsonFormat(output['format']) ||
        generation is Map &&
            (generation['responseMimeType'] ??
                    generation['response_mime_type']) ==
                'application/json';
  }

  /// 解析用户配置的 `extraBody` JSON 对象；为空或格式无效时返回空映射。
  Map<String, dynamic> decodeExtraBody() {
    final trimmed = extraBody.trim();
    if (trimmed.isEmpty) return const <String, dynamic>{};
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {
      // 非法 JSON 不阻断主请求构造。
    }
    return const <String, dynamic>{};
  }
}

/// 清洗并合并请求头，过滤含回车换行的键名或键值。
Map<String, String> sanitizeAndMergeHeaders(
  Map<String, String> base,
  Map<String, String>? extra, {
  String apiKey = '',
}) {
  final out = <String, String>{};
  void putSafe(String rawKey, String rawValue) {
    final k = rawKey.trim();
    if (k.isEmpty || k.contains('\r') || k.contains('\n')) return;
    if (rawValue.contains('\r') || rawValue.contains('\n')) return;
    out[k] = rawValue;
  }

  base.forEach(putSafe);
  if (extra != null) {
    extra.forEach((k, v) {
      putSafe(k, v.replaceAll('{key}', apiKey));
    });
  }
  return out;
}

/// 在 `authType` 为 `query` 且密钥非空时，把 `key` 写入 URI 查询参数。
Uri appendQueryKeyIfNeeded(
  Uri uri, {
  required String apiKey,
  required String? authTypeOverride,
}) {
  final mode = (authTypeOverride ?? '').trim().toLowerCase();
  final trimmedKey = apiKey.trim();
  if (mode != 'query' || trimmedKey.isEmpty) return uri;
  final params = <String, String>{...uri.queryParameters, 'key': trimmedKey};
  return uri.replace(queryParameters: params);
}

/// 从错误响应 JSON 或纯文本中提取简明错误摘要。
String extractProtocolErrorDetail(String rawBody, {int maxChars = 240}) {
  final trimmed = rawBody.trim();
  if (trimmed.isEmpty) return '';
  try {
    final decoded = jsonDecode(trimmed);
    if (decoded is Map) {
      final err = decoded['error'];
      if (err is Map) {
        final msg = err['message']?.toString().trim() ?? '';
        if (msg.isNotEmpty) {
          return msg.length > maxChars ? msg.substring(0, maxChars) : msg;
        }
      } else if (err is String && err.trim().isNotEmpty) {
        final msg = err.trim();
        return msg.length > maxChars ? msg.substring(0, maxChars) : msg;
      }
      final topMsg = decoded['message']?.toString().trim() ?? '';
      if (topMsg.isNotEmpty) {
        return topMsg.length > maxChars
            ? topMsg.substring(0, maxChars)
            : topMsg;
      }
    }
  } catch (_) {
    // 非 JSON 文本直接截断返回。
  }
  final singleLine = trimmed.replaceAll(RegExp(r'\s+'), ' ');
  return singleLine.length > maxChars
      ? singleLine.substring(0, maxChars)
      : singleLine;
}

/// Provider 协议接口。
abstract class OxProviderProtocol {
  const OxProviderProtocol();

  /// 当前模型与思考模式允许用户单独调整的采样参数。
  OxAgentSamplingSupport agentSamplingSupport(
    String model,
    OxProviderRequestOptions options,
  ) => const OxAgentSamplingSupport();

  /// 稳定协议标识（如 `openai`、`openai-responses`、`anthropic`、`gemini`）。
  String get id;

  /// 协议技术名称。
  String get displayName;

  /// 默认鉴权方式。
  OxProviderAuthType get authType;

  /// 拼出对话端点模板或地址。
  String chatUrl(String baseUrl);

  /// 校验并解析 HTTP/HTTPS URI；非法地址抛出清晰 [FormatException]。
  static Uri parseHttpUri(String raw, String originalBaseUrl) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      throw FormatException('无效的接口地址: $originalBaseUrl');
    }
    return uri;
  }

  /// 解析实际请求 URI（处理路径中的模型名及 query 鉴权参数）。
  Uri resolveChatUri({
    required String baseUrl,
    required String model,
    String apiKey = '',
    String? authTypeOverride,
    bool stream = true,
  }) {
    final raw = chatUrl(baseUrl);
    return appendQueryKeyIfNeeded(
      parseHttpUri(raw, baseUrl),
      apiKey: apiKey,
      authTypeOverride: authTypeOverride,
    );
  }

  /// 解析模型列表探测 URI（供连接测试使用）。
  Uri resolveModelsUri({
    required String baseUrl,
    String apiKey = '',
    String? authTypeOverride,
  }) {
    final base = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final url = base.endsWith('/models') ? base : '$base/models';
    return appendQueryKeyIfNeeded(
      parseHttpUri(url, baseUrl),
      apiKey: apiKey,
      authTypeOverride: authTypeOverride,
    );
  }

  /// 构造请求体。
  ///
  /// [messages] 为统一规范化消息数组；[tools] 为 OpenAI function 结构的工具声明。
  Map<String, dynamic> buildRequestBody({
    required String model,
    required List<Map<String, dynamic>> messages,
    List<Map<String, dynamic>> tools = const <Map<String, dynamic>>[],
    double? temperature,
    int? maxTokens,
    bool stream = true,
    OxProviderRequestOptions? options,
  });

  /// 解析单条 SSE `data:` 负载的正文增量；无正文时返回空串。
  String parseStreamLine(String data);

  /// 解析单条 SSE `data:` 负载中的工具调用；无则返回空列表。
  List<OxProviderToolCall> parseStreamToolCalls(String data);

  /// 解析单条 SSE `data:` 负载，拆出正文、思考、工具调用分片或流内错误。
  OxProviderStreamEvent? parseStreamEvent(String data);

  /// 解析非流式完整响应体。
  OxProviderStreamEvent? parseResponseBody(String rawBody);

  /// 构造鉴权与自定义请求头。
  Map<String, String> buildAuthHeaders({
    required String apiKey,
    String? headerName,
    String? authTypeOverride,
    Map<String, String>? customHeaders,
  });
}
