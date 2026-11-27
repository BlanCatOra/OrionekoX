/// 首个 API 请求中可在消息详情显示的参数，字段名沿用各协议。
class OxRequestParameters {
  OxRequestParameters._(this.protocol, Map<String, Object> fields)
    : fields = Map.unmodifiable(fields);

  final String protocol;
  final Map<String, Object> fields;

  static const _paths = <String, List<String>>{
    'openai': [
      'model',
      'temperature',
      'top_p',
      'top_k',
      'max_tokens',
      'max_completion_tokens',
      'presence_penalty',
      'frequency_penalty',
      'seed',
      'reasoning_effort',
      'thinking.type',
    ],
    'openai-responses': [
      'model',
      'temperature',
      'top_p',
      'max_output_tokens',
      'reasoning.effort',
    ],
    'anthropic': [
      'model',
      'temperature',
      'top_p',
      'top_k',
      'max_tokens',
      'thinking.type',
      'thinking.budget_tokens',
      'output_config.effort',
    ],
    'gemini': [
      'model',
      'generationConfig.temperature',
      'generationConfig.topP',
      'generationConfig.topK',
      'generationConfig.maxOutputTokens',
      'generationConfig.presencePenalty',
      'generationConfig.frequencyPenalty',
      'generationConfig.seed',
      'generationConfig.thinkingConfig.thinkingLevel',
      'generationConfig.thinkingConfig.thinkingBudget',
      'generationConfig.thinkingConfig.includeThoughts',
    ],
  };

  static const _effort = {
    'auto',
    'off',
    'none',
    'minimal',
    'low',
    'medium',
    'high',
    'xhigh',
    'max',
  };
  static const _types = {'enabled', 'disabled', 'adaptive'};
  static final _modelId = RegExp(
    r'^[\p{L}\p{N}][\p{L}\p{N}._@+-]*(?:[/:][\p{L}\p{N}._@+-]+)*$',
    unicode: true,
  );
  static final _credential = RegExp(
    r'^(?:sk-|AIza|Bearer\b|gh[pousr]_)',
    caseSensitive: false,
  );

  static Object? _scalar(String path, Object? value) {
    if (path == 'model') {
      return value is String &&
              value.length <= 256 &&
              _modelId.hasMatch(value) &&
              !_credential.hasMatch(value)
          ? value
          : null;
    }
    if (path.endsWith('effort') || path.endsWith('thinkingLevel')) {
      return value is String && value.length <= 16 && _effort.contains(value.toLowerCase())
          ? value
          : null;
    }
    if (path == 'thinking.type') {
      return value is String && _types.contains(value) ? value : null;
    }
    if (path.endsWith('includeThoughts')) return value is bool ? value : null;
    return value is num && value.isFinite ? value : null;
  }

  static OxRequestParameters? _select(
    String protocol,
    Object? Function(String) read,
  ) {
    final fields = <String, Object>{};
    for (final path in _paths[protocol] ?? const <String>[]) {
      if (_scalar(path, read(path)) case final value?) fields[path] = value;
    }
    return fields.isEmpty ? null : OxRequestParameters._(protocol, fields);
  }

  static OxRequestParameters? capture(String protocol, Map body, Uri endpoint) {
    return _select(protocol, (path) {
      if (protocol == 'gemini' && path == 'model') {
        final segments = endpoint.pathSegments;
        if (segments.length < 2 || segments[segments.length - 2] != 'models') {
          return null;
        }
        return RegExp(r'^([^/:]+):(?:streamGenerateContent|generateContent)$')
            .firstMatch(segments.last)
            ?.group(1);
      }
      Object? value = body;
      for (final key in path.split('.')) {
        if (value is! Map) return null;
        value = value[key];
      }
      return value;
    });
  }

  Map<String, dynamic> toJson() => {'protocol': protocol, 'fields': fields};

  static OxRequestParameters? read(Object? data) {
    if (data case {'protocol': String protocol, 'fields': Map fields}) {
      return _select(protocol, (path) => fields[path]);
    }
    return null;
  }
}
